import Foundation
import Observation
import UIKit

// Gets The Story So Far ready before the reader asks for it. While a book is open the
// worker recaps the chapters already read (newest first) and keeps up as the reader goes,
// saving every piece on the phone. It is only ever given the book's text up to the saved
// reading position (`ReaderModel.storySource`), so it can't recap, or show, anything ahead.

// MARK: - What a chapter needs

/// Decides, from what's saved, whether a chapter's recap can be shown and whether it needs
/// (re)making. Kept apart from the worker so the rules can be tested on their own.
enum RecapPlan {
    /// Tries per chapter before it waits for the reader to ask again.
    static let maxAttempts = 3
    /// With the sheet open, the chapter being read is brought up to date once the reader is
    /// about a page past its recap; in the background, once they've read another piece.
    static let refreshAfterEager = 2_000
    static let refreshAfterQuiet = RecapText.chunkCharacters

    enum Need: Equatable {
        case nothing
        case make
        /// Failed too often (or can't work at all); only the reader's "Try again" retries.
        case blocked(RecapFailure)
    }

    struct Status: Equatable {
        /// The saved recap, when it is safe to show.
        var shown: RecapCache.Entry?
        var need: Need
    }

    /// - Parameters:
    ///   - length: characters of the chapter the reader has read (all of it when complete).
    ///   - refreshAfter: how far past a part-read chapter's recap the reader may be before
    ///     it is redone.
    static func status(
        length: Int,
        complete: Bool,
        entry: RecapCache.Entry?,
        failure: RecapCache.Failure?,
        refreshAfter: Int
    ) -> Status {
        // A recap that covers more text than the reader has read (their place was moved
        // back) would spoil what's ahead: never show it.
        let shown = entry.flatMap { $0.length <= length ? $0 : nil }
        let fresh = shown.map { complete ? $0.length == length : length - $0.length < refreshAfter } ?? false
        if fresh { return Status(shown: shown, need: .nothing) }
        if let failure, failure.length == length,
           failure.attempts >= maxAttempts || failure.reason == .language
        {
            return Status(shown: shown, need: .blocked(failure.reason))
        }
        return Status(shown: shown, need: .make)
    }
}

// MARK: - The worker

@MainActor
@Observable
final class RecapWorker {
    struct Card: Identifiable, Equatable {
        enum State: Equatable {
            case ready
            /// An older recap is showing while a newer one is made.
            case updating
            case waiting
            case working
            case failed(RecapFailure)
        }

        let index: Int
        let title: String
        /// False for the chapter the reader is in the middle of.
        let complete: Bool
        var summary: String?
        var hasGaps = false
        var state: State
        var id: Int { index }
    }

    /// A recap per chapter read, in reading order.
    private(set) var cards: [Card] = []
    private(set) var limitLabel = ""
    /// The chapter being recapped right now.
    private(set) var workingIndex: Int?
    /// Why work stopped with chapters still to do (the model is busy or unavailable).
    private(set) var stalled: RecapFailure?

    /// The text the recaps may draw on: the book up to the reader's saved place.
    @ObservationIgnored private(set) var source: StorySource?
    @ObservationIgnored private var cache = RecapCache()
    /// True while the sheet is open: work regardless of battery, and keep trying.
    @ObservationIgnored private var eager = false
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var runID = 0
    /// Characters of the chapter in hand that the model is being shown.
    @ObservationIgnored private var workingLength = 0
    /// Chapters (at a given length) that failed since the book was opened or the sheet was
    /// last shown, so one bad chapter isn't hammered in a loop.
    @ObservationIgnored private var attempted: Set<Attempt> = []

    @ObservationIgnored private let generate: RecapGenerator
    @ObservationIgnored private let mayWorkQuietly: @MainActor () -> Bool
    @ObservationIgnored private let quietPause: Duration
    @ObservationIgnored private let busyPause: Duration

    private struct Attempt: Hashable {
        let index: Int
        let length: Int
    }

    /// - Parameters:
    ///   - generate: the model (a stand-in in tests).
    ///   - mayWorkQuietly: whether background work is welcome right now.
    ///   - quietPause: a breather between chapters in the background, so page turns stay smooth.
    ///   - busyPause: how long to wait when the model is busy while the sheet is open.
    init(
        generate: @escaping RecapGenerator = Recapper.patient(),
        mayWorkQuietly: @escaping @MainActor () -> Bool = RecapWorker.deviceIsRelaxed,
        quietPause: Duration = .milliseconds(800),
        busyPause: Duration = .seconds(30)
    ) {
        self.generate = generate
        self.mayWorkQuietly = mayWorkQuietly
        self.quietPause = quietPause
        self.busyPause = busyPause
    }

    /// Background recaps wait while the phone is saving power, running hot, or the app
    /// isn't on screen (the system limits the model in the background anyway).
    static func deviceIsRelaxed() -> Bool {
        let process = ProcessInfo.processInfo
        guard !process.isLowPowerModeEnabled else { return false }
        guard process.thermalState == .nominal || process.thermalState == .fair else { return false }
        return UIApplication.shared.applicationState == .active
    }

    // MARK: Driving it

    /// Hands over the book's text up to the reader's place and starts on whatever isn't
    /// recapped yet. `eager` is the sheet being open; otherwise this is quiet preparation.
    func refresh(_ source: StorySource, eager: Bool) {
        if self.source?.bookKey != source.bookKey {
            stop()
            cache = RecapCache.load(bookKey: source.bookKey)
            attempted = []
        }
        // If the reader's place moved back behind the text in hand, drop that work.
        if let workingIndex {
            let now = source.chapters.first(where: { $0.index == workingIndex })
            if (now?.length ?? 0) < workingLength { stop() }
        }
        self.source = source
        limitLabel = source.limitLabel
        if eager {
            self.eager = true
            attempted = []
        }
        stalled = nil
        rebuildCards()
        start()
    }

    /// The sheet closed: carry on quietly with what's left.
    func sheetClosed() {
        eager = false
    }

    /// Stops work (the book closed or the app left the screen). Nothing made is lost.
    func pause() {
        stop()
        rebuildCards()
    }

    /// Picks work back up after a stall.
    func resume() {
        stalled = nil
        attempted = []
        rebuildCards()
        start()
    }

    /// Throws a chapter's recap away and makes it again (the reader's "Redo" or "Try again").
    func redo(_ index: Int) {
        guard let source else { return }
        if workingIndex == index { stop() }
        cache.chapters[index] = nil
        cache.pieces?[index] = nil
        cache.failures?[index] = nil
        cache.save(bookKey: source.bookKey)
        attempted = attempted.filter { $0.index != index }
        stalled = nil
        eager = true
        rebuildCards()
        start()
    }

    /// Chapters still without an up-to-date recap.
    var remaining: Int {
        cards.filter { $0.state == .waiting || $0.state == .working || $0.state == .updating }.count
    }

    var workingTitle: String? {
        guard let workingIndex else { return nil }
        return cards.first(where: { $0.index == workingIndex })?.title
    }

    /// Waits for the current run to end. For tests.
    func idle() async {
        while let task = runTask { await task.value }
    }

    // MARK: The run

    private func start() {
        guard runTask == nil, source != nil, nextChapter() != nil else { return }
        runID += 1
        let id = runID
        runTask = Task(priority: eager ? .userInitiated : .utility) { [weak self] in
            guard let self else { return }
            await self.work(id)
        }
    }

    private func stop() {
        runTask?.cancel()
        runTask = nil
        runID += 1
        workingIndex = nil
    }

    /// Recaps chapters one at a time, newest first (what the reader needs most), until
    /// there's nothing left, the model stalls, or the run is replaced.
    private func work(_ id: Int) async {
        var stalls = 0
        var first = true
        run: while id == runID, !Task.isCancelled {
            if !eager {
                guard mayWorkQuietly() else { break }
                if !first {
                    try? await Task.sleep(for: quietPause)
                    guard id == runID, !Task.isCancelled else { return }
                }
            }
            first = false
            guard let source, let chapter = nextChapter() else { break }
            let index = chapter.index
            workingIndex = index
            workingLength = chapter.length
            rebuildCards()

            let outcome: Result<ChapterRecap, Error>
            do {
                let recap = try await Recapper.recap(
                    chapter.text,
                    chapterTitle: chapter.title,
                    bookTitle: source.bookTitle,
                    known: cache.pieces?[index] ?? [:],
                    generate: generate
                ) { [weak self] key, piece in
                    await self?.store(piece, key: key, chapter: index, run: id)
                }
                outcome = .success(recap)
            } catch {
                outcome = .failure(error)
            }
            // Replaced or stopped while the model was thinking: that run's result is void.
            guard id == runID, !Task.isCancelled else { return }
            workingIndex = nil

            switch outcome {
            case .success(let recap):
                stalls = 0
                stalled = nil
                cache.chapters[index] = .init(
                    title: chapter.title, summary: recap.summary, length: chapter.length,
                    hasGaps: recap.hasGaps ? true : nil
                )
                cache.failures?[index] = nil
                if chapter.complete {
                    // The chapter's recap is final; its pieces aren't needed again.
                    cache.pieces?[index] = nil
                } else {
                    let keep = Set(recap.pieceKeys)
                    let kept = cache.pieces?[index]?.filter { keep.contains($0.key) }
                    cache.pieces?[index] = kept
                }
                cache.save(bookKey: source.bookKey)
            case .failure(let error):
                if error is CancellationError { return }
                let failure = RecapFailure.classify(error)
                switch failure {
                case .unavailable:
                    stalled = failure
                    break run
                case .busy:
                    // Already waited and asked again (`Recapper.patient`). With the sheet
                    // open, give it a longer pause; otherwise leave it for the next time.
                    stalled = failure
                    stalls += 1
                    guard eager, stalls <= 4 else { break run }
                    rebuildCards()
                    try? await Task.sleep(for: busyPause)
                    guard id == runID, !Task.isCancelled else { return }
                    stalled = nil
                default:
                    let before = cache.failures?[index]
                    let attempts = (before?.length == chapter.length ? before?.attempts ?? 0 : 0) + 1
                    var failures = cache.failures ?? [:]
                    failures[index] = .init(length: chapter.length, attempts: attempts, reason: failure)
                    cache.failures = failures
                    // Forget the pieces it wouldn't take, so the next try asks again.
                    let taken = cache.pieces?[index]?.filter { $0.value.summary != nil }
                    cache.pieces?[index] = taken
                    cache.save(bookKey: source.bookKey)
                    attempted.insert(Attempt(index: index, length: chapter.length))
                }
            }
            rebuildCards()
        }
        guard id == runID else { return }
        runTask = nil
        workingIndex = nil
        rebuildCards()
    }

    /// Saves a piece the moment it's made, so closing the book mid-chapter keeps it.
    private func store(_ piece: RecapCache.Piece, key: String, chapter: Int, run id: Int) {
        guard id == runID, let source else { return }
        var pieces = cache.pieces ?? [:]
        pieces[chapter, default: [:]][key] = piece
        cache.pieces = pieces
        cache.save(bookKey: source.bookKey)
    }

    // MARK: Reading the cache

    private var refreshAfter: Int { eager ? RecapPlan.refreshAfterEager : RecapPlan.refreshAfterQuiet }

    private func status(of chapter: StorySource.Chapter) -> RecapPlan.Status {
        RecapPlan.status(
            length: chapter.length,
            complete: chapter.complete,
            entry: cache.chapters[chapter.index],
            failure: cache.failures?[chapter.index],
            refreshAfter: refreshAfter
        )
    }

    private func worthy(_ chapter: StorySource.Chapter) -> Bool {
        chapter.length >= RecapText.minimumCharacters
    }

    private func nextChapter() -> StorySource.Chapter? {
        guard let source else { return nil }
        return source.chapters.reversed().first { chapter in
            worthy(chapter) && status(of: chapter).need == .make
                && !attempted.contains(Attempt(index: chapter.index, length: chapter.length))
        }
    }

    private func rebuildCards() {
        guard let source else {
            cards = []
            return
        }
        cards = source.chapters.filter(worthy).map { chapter in
            let status = status(of: chapter)
            let state: Card.State
            if chapter.index == workingIndex {
                state = status.shown == nil ? .working : .updating
            } else {
                switch status.need {
                case .nothing:
                    state = .ready
                case .blocked(let why):
                    state = .failed(why)
                case .make:
                    if attempted.contains(Attempt(index: chapter.index, length: chapter.length)) {
                        state = .failed(cache.failures?[chapter.index]?.reason ?? .unknown)
                    } else {
                        state = status.shown == nil ? .waiting : .updating
                    }
                }
            }
            return Card(
                index: chapter.index,
                title: chapter.title,
                complete: chapter.complete,
                summary: status.shown?.summary,
                hasGaps: status.shown?.hasGaps ?? false,
                state: state
            )
        }
    }
}
