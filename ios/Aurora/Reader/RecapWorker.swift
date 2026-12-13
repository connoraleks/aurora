import Foundation
import Observation
import UIKit

// Gets The Story So Far ready before the reader asks for it. While a book is open the
// worker goes through the chapters already read, in order, and keeps up as the reader
// goes, saving every piece on the phone. For each chapter it recaps the text knowing who
// the people in it are (`StoryContext`), then notes the people the chapter names for the
// who's who. It is only ever given the book's text up to the saved reading
// position (`ReaderModel.storySource`), so it can't recap, or show, anything ahead.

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
        // A recap made on its own (before who's who was known), or made the old way, shows,
        // but is due to be made again.
        let fresh = shown.map {
            $0.informed == true && ($0.recipe ?? 1) >= RecapText.recipe
                && (complete ? $0.length == length : length - $0.length < refreshAfter)
        } ?? false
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
    /// What else is going on when no chapter is being recapped ("Noting who's who…").
    private(set) var note: String?
    /// Why work stopped with chapters still to do (the model is busy or unavailable).
    private(set) var stalled: RecapFailure?
    /// The first-person narrator's name, once found or given by the reader.
    private(set) var narrator: String?
    /// Whether the book is told as "I" (so there is a narrator to name).
    private(set) var firstPerson = false

    /// The text the recaps may draw on: the book up to the reader's saved place.
    @ObservationIgnored private(set) var source: StorySource?
    @ObservationIgnored private var cache = RecapCache()
    /// What is known from earlier books of the series, and which books that came from.
    @ObservationIgnored private var series = SeriesMemory()
    @ObservationIgnored private var seriesBooks: [StorySource.EarlierBook] = []
    /// True while the sheet is open: work regardless of battery, and keep trying.
    @ObservationIgnored private var eager = false
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var runID = 0
    /// Characters of the chapter in hand that the model is being shown.
    @ObservationIgnored private var workingLength = 0
    /// Chapters (at a given length) that failed since the book was opened or the sheet was
    /// last shown, so one bad chapter isn't hammered in a loop.
    @ObservationIgnored private var attempted: Set<Attempt> = []
    /// The same for the quick stand-alone recap and for going through a chapter's names.
    @ObservationIgnored private var quickTried: Set<Attempt> = []
    @ObservationIgnored private var unindexable: Set<Int> = []
    @ObservationIgnored private var lookedForNarrator = false
    /// Chapters the reader asked to have made again.
    @ObservationIgnored private var redoing: Set<Int> = []

    @ObservationIgnored private let generate: RecapGenerator
    @ObservationIgnored private let vary: RecapGenerator
    @ObservationIgnored private let mayWorkQuietly: @MainActor () -> Bool
    @ObservationIgnored private let quietPause: Duration
    @ObservationIgnored private let busyPause: Duration

    private struct Attempt: Hashable {
        let index: Int
        let length: Int
    }

    private enum Step {
        /// A recap of the newest chapter on its own, so the reader has something at once.
        case quick(StorySource.Chapter)
        case narrator
        /// A recap knowing who's who.
        case recap(StorySource.Chapter)
        /// Going through a finished chapter for the who's who.
        case index(StorySource.Chapter)
    }

    /// - Parameters:
    ///   - generate: the model (a stand-in in tests). The same text gives the same recap.
    ///   - vary: the model with some chance in it, for "Redo". Defaults to `generate`.
    ///   - mayWorkQuietly: whether background work is welcome right now.
    ///   - quietPause: a breather between steps in the background, so page turns stay smooth.
    ///   - busyPause: how long to wait when the model is busy while the sheet is open.
    init(
        generate: @escaping RecapGenerator,
        vary: RecapGenerator? = nil,
        mayWorkQuietly: @escaping @MainActor () -> Bool = RecapWorker.deviceIsRelaxed,
        quietPause: Duration = .milliseconds(800),
        busyPause: Duration = .seconds(30)
    ) {
        self.generate = generate
        self.vary = vary ?? generate
        self.mayWorkQuietly = mayWorkQuietly
        self.quietPause = quietPause
        self.busyPause = busyPause
    }

    /// The worker the reader uses: the on-device model.
    static func onDevice() -> RecapWorker {
        RecapWorker(generate: Recapper.patient(Recapper.model), vary: Recapper.patient(Recapper.varied))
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
        let newBook = self.source?.bookKey != source.bookKey
        if newBook {
            stop()
            cache = RecapCache.load(bookKey: source.bookKey)
            attempted = []
            quickTried = []
            unindexable = []
            redoing = []
        }
        if newBook || source.earlierBooks != seriesBooks {
            // Read afresh from the earlier books' saved recaps, never copied into this
            // book's, so it holds exactly what the reader has read of them.
            seriesBooks = source.earlierBooks
            series = SeriesMemory.gather(seriesBooks.map { (title: $0.title, cache: RecapCache.load(bookKey: $0.bookKey)) })
            publishCast()
        }
        // If the reader's place moved back behind the text in hand, drop that work.
        if let workingIndex {
            let now = source.chapters.first(where: { $0.index == workingIndex })
            if (now?.length ?? 0) < workingLength { stop() }
        }
        self.source = source
        limitLabel = source.limitLabel
        lookedForNarrator = false
        if eager {
            self.eager = true
            attempted = []
            quickTried = []
            unindexable = []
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
        quickTried = []
        unindexable = []
        lookedForNarrator = false
        rebuildCards()
        start()
    }

    /// Throws a chapter's recap away and makes it again, differently (the reader's "Redo"
    /// or "Try again"). The story so far picks the new recap up the next time it's needed.
    func redo(_ index: Int) {
        guard let source else { return }
        stop()
        cache.chapters[index] = nil
        cache.pieces?[index] = nil
        cache.failures?[index] = nil
        cache.save(bookKey: source.bookKey)
        attempted = attempted.filter { $0.index != index }
        quickTried = quickTried.filter { $0.index != index }
        redoing.insert(index)
        stalled = nil
        eager = true
        rebuildCards()
        start()
    }

    /// The reader says who tells the story (or, with an empty name, that no one person
    /// does). Recaps written with a different name are made again.
    func setNarrator(_ raw: String) {
        guard let source else { return }
        let name = Narrator.clean(raw)
        stop()
        var cast = cache.cast ?? RecapCache.Cast()
        cast.narrator = name
        cast.chosenByReader = true
        if name != nil { cast.firstPerson = true }
        cache.cast = cast
        for (index, entry) in cache.chapters where entry.narrator != nil && entry.narrator != name {
            cache.chapters[index] = nil
        }
        cache.pieces = nil
        cache.save(bookKey: source.bookKey)
        publishCast()
        attempted = []
        quickTried = []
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

    /// What the question box tells the model about the story: the earlier chapters in
    /// outline, the chapters that mention the names asked about, the latest recaps, and
    /// who those names are.
    func notes(for question: String) -> String {
        guard let source else { return "" }
        let narrator = teller
        let recaps = shownRecaps(in: source)
        var lines: [String] = []
        if let narrator { lines.append("The narrator, who says \"I\", is \(narrator).") }
        if !series.previously.isEmpty { lines.append("Earlier in the series: \(series.previously)") }
        let latest = recaps.suffix(3)
        let older = recaps.dropLast(3)
        if !older.isEmpty {
            lines.append("The story so far: \(StoryDigest.outline(older.map { $0.summary }, budget: Self.outlineBudget))")
        }
        // Descriptions come from finished chapters, which the reader is past.
        let limit = source.chapters.last.map { $0.complete ? $0.index + 1 : $0.index } ?? 0
        let who = whosWho(before: limit, in: source)
        let asked = StoryNames.mentioned(in: question, known: Set(who.keys).union((cache.names ?? [:]).keys))
        // The chapters where the people asked about appear, most recent last.
        var theirs: Set<Int> = []
        for name in asked {
            for chapter in cache.names?[name]?.chapters ?? [] where chapter < limit { theirs.insert(chapter) }
        }
        let relevant = older.filter { theirs.contains($0.index) }.suffix(3)
        if !relevant.isEmpty {
            lines.append("Chapters that mention \(asked.joined(separator: ", ")):\n"
                + relevant.map { "\($0.title): \(RecapText.trimmed($0.summary, to: 350))" }.joined(separator: "\n"))
        }
        if !latest.isEmpty {
            lines.append("The latest chapters:\n"
                + latest.map { "\($0.title): \(RecapText.trimmed($0.summary, to: 450))" }.joined(separator: "\n"))
        }
        let known = asked.prefix(StoryContext.mostNames).compactMap { name in who[name].map { "- \(name): \($0)" } }
        if !known.isEmpty { lines.append("Who's who:\n" + known.joined(separator: "\n")) }
        return lines.joined(separator: "\n")
    }

    /// Room for the outline of the earlier chapters in the question box's notes.
    private static let outlineBudget = 900

    // MARK: The run

    private func start() {
        guard runTask == nil, source != nil, nextStep() != nil else { return }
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
        note = nil
    }

    /// Throws when this run has been stopped or replaced, so a step that was waiting on
    /// the model doesn't write its result over newer state.
    private func check(_ id: Int?) throws {
        guard let id else { return }
        if id != runID || Task.isCancelled { throw CancellationError() }
    }

    /// Takes one step at a time until there's nothing left, the model stalls, or the run
    /// is replaced.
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
            guard let source, let step = nextStep() else { break }
            do {
                switch step {
                case .narrator:
                    try await findNarrator(in: source, run: id)
                case .quick(let chapter):
                    try await recap(chapter, in: source, informed: false, run: id)
                case .recap(let chapter):
                    try await recap(chapter, in: source, informed: true, run: id)
                case .index(let chapter):
                    try await index(chapter, in: source, run: id)
                }
                guard id == runID, !Task.isCancelled else { return }
                stalls = 0
                stalled = nil
            } catch {
                // Replaced or stopped while the model was thinking: that run's work is void.
                guard id == runID, !Task.isCancelled, !(error is CancellationError) else { return }
                workingIndex = nil
                note = nil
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
                    fail(step, failure, in: source)
                }
            }
            workingIndex = nil
            note = nil
            rebuildCards()
        }
        guard id == runID else { return }
        runTask = nil
        workingIndex = nil
        note = nil
        rebuildCards()
    }

    /// What to do next. Chapters are taken oldest first, because each recap draws on the
    /// ones before it; a chapter's names are gone through before the next chapter starts.
    private func nextStep() -> Step? {
        guard let source else { return nil }
        let chapters = source.chapters.filter(worthy)
        func due(_ chapter: StorySource.Chapter) -> Bool {
            status(of: chapter).need == .make && !attempted.contains(attempt(chapter))
        }
        if let again = chapters.first(where: { redoing.contains($0.index) && due($0) }) { return .recap(again) }
        // With the sheet open and nothing to show for the newest chapter, recap it on its
        // own first; it is made again with the story so far when its turn comes.
        if eager, let newest = chapters.last, status(of: newest).shown == nil, due(newest),
           !quickTried.contains(attempt(newest)), chapters.first(where: due)?.index != newest.index,
           cache.failures?[newest.index]?.length != newest.length
        {
            return .quick(newest)
        }
        if narratorDue { return .narrator }
        for chapter in chapters {
            if due(chapter) { return .recap(chapter) }
            if chapter.complete, cache.indexed?[chapter.index] != chapter.length, !unindexable.contains(chapter.index) {
                return .index(chapter)
            }
        }
        return nil
    }

    private func fail(_ step: Step, _ failure: RecapFailure, in source: StorySource) {
        switch step {
        case .narrator:
            // Count it as a look, so a book the model can't read isn't scanned on every page.
            var cast = cache.cast ?? RecapCache.Cast()
            cast.scanned = source.chapters.reduce(0) { $0 + $1.length }
            cast.tries += 1
            cache.cast = cast
            cache.save(bookKey: source.bookKey)
        case .quick(let chapter):
            quickTried.insert(attempt(chapter))
        case .index(let chapter):
            unindexable.insert(chapter.index)
        case .recap(let chapter):
            let index = chapter.index
            let before = cache.failures?[index]
            let attempts = (before?.length == chapter.length ? before?.attempts ?? 0 : 0) + 1
            var failures = cache.failures ?? [:]
            failures[index] = .init(length: chapter.length, attempts: attempts, reason: failure)
            cache.failures = failures
            // Forget the pieces it wouldn't take, so the next try asks again.
            let taken = cache.pieces?[index]?.filter { $0.value.summary != nil }
            cache.pieces?[index] = taken
            cache.save(bookKey: source.bookKey)
            attempted.insert(attempt(chapter))
        }
    }

    // MARK: The steps

    private func recap(_ chapter: StorySource.Chapter, in source: StorySource, informed: Bool, run id: Int) async throws {
        let index = chapter.index
        workingIndex = index
        workingLength = chapter.length
        rebuildCards()
        if !informed { quickTried.insert(attempt(chapter)) }
        var story: StoryContext?
        if informed { story = context(for: chapter, in: source) }
        let recap = try await Recapper.recap(
            chapter.text,
            chapterTitle: chapter.title,
            bookTitle: source.bookTitle,
            context: story,
            known: cache.pieces?[index] ?? [:],
            generate: redoing.contains(index) ? vary : generate
        ) { [weak self] key, piece in
            await self?.store(piece, key: key, chapter: index, run: id)
        }
        try check(id)
        redoing.remove(index)
        cache.chapters[index] = .init(
            title: chapter.title, summary: recap.summary, length: chapter.length,
            hasGaps: recap.hasGaps ? true : nil, informed: informed ? true : nil, narrator: story?.narrator,
            recipe: RecapText.recipe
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
    }

    /// Saves a piece the moment it's made, so closing the book mid-chapter keeps it.
    private func store(_ piece: RecapCache.Piece, key: String, chapter: Int, run id: Int) {
        guard id == runID, let source else { return }
        var pieces = cache.pieces ?? [:]
        pieces[chapter, default: [:]][key] = piece
        cache.pieces = pieces
        cache.save(bookKey: source.bookKey)
    }

    /// What a chapter's recap is told: the narrator, who's who, and how the chapter before
    /// went.
    private func context(for chapter: StorySource.Chapter, in source: StorySource) -> StoryContext {
        var context = StoryContext(narrator: teller)
        if let last = shownRecaps(in: source, before: chapter.index).last {
            context.before = "\(last.title): \(RecapText.trimmed(last.summary, to: StoryContext.beforeBudget))"
        }
        context.names = whosWho(before: chapter.index, in: source, returningOnly: true)
        return context
    }

    /// The recaps that may be shown, oldest first, with the narrator called by name;
    /// only those of chapters before `limit` when one is given.
    private func shownRecaps(in source: StorySource, before limit: Int? = nil) -> [(index: Int, title: String, summary: String)] {
        let narrator = teller
        var result: [(index: Int, title: String, summary: String)] = []
        for chapter in source.chapters where worthy(chapter) {
            if let limit, chapter.index >= limit { break }
            guard let entry = status(of: chapter).shown else { continue }
            result.append((index: chapter.index, title: chapter.title, summary: RecapText.naming(entry.summary, narrator: narrator)))
        }
        return result
    }

    /// How many chapters someone can be away before a recap is reminded who they are.
    private static let absence = 3

    /// The who's who as it stood before a chapter: each name's description (only when it
    /// comes from an earlier chapter, or an earlier book of the series) and, after a gap,
    /// where it was last seen.
    ///
    /// A recap is only reminded of people who are back after a gap, or known from an
    /// earlier book and new to this one (`returningOnly`). The model's lines on people
    /// are wrong often enough that someone who is in every chapter is better left to the
    /// passage itself; the question box gets every line.
    private func whosWho(before index: Int, in source: StorySource, returningOnly: Bool = false) -> [String: String] {
        var titles: [Int: String] = [:]
        for chapter in source.chapters { titles[chapter.index] = chapter.title }
        let names = cache.names ?? [:]
        func lastSeen(_ name: String) -> Int? { names[name]?.chapters.last(where: { $0 < index }) }
        func away(_ last: Int?) -> Bool { last.map { index - $0 >= Self.absence } ?? true }

        var result: [String: String] = [:]
        // People known from earlier books, until this book has its own word on them.
        for (name, line) in series.names where !returningOnly || away(lastSeen(name)) {
            result[name] = line
        }
        for (name, entry) in names {
            guard let about = entry.line(before: index) else { continue }
            let last = lastSeen(name)
            guard !returningOnly || away(last) else { continue }
            var line = about
            if let last, away(last), let title = titles[last] {
                line += (line.hasSuffix(".") ? "" : ".") + " Not seen since \(title)."
            }
            result[name] = line
        }
        return result
    }

    /// Goes through a finished chapter for the who's who: which names appear in it (found
    /// without the model), and for the people who matter by now, who they are. The model
    /// is asked twice about each, with different parts of everything read so far that
    /// mention them, and its line is kept only when the two answers agree and the book
    /// backs them (`StoryNames.settled`).
    private func index(_ chapter: StorySource.Chapter, in source: StorySource, run id: Int) async throws {
        note = "Noting who's who in \(chapter.title)\u{2026}"
        let found = await Self.names(in: chapter.text)
        try check(id)
        var names = cache.names ?? [:]
        // Someone already known counts as seen here even when they are only mentioned in
        // passing, so a recap isn't reminded of them chapter after chapter as if they
        // had just come back.
        let known = Set(names.keys).union(series.names.keys)
        let passing = await Self.present(in: chapter.text, known: known)
        try check(id)
        for name in Set(found.keys).union(passing) {
            var entry = names[name] ?? RecapCache.Name()
            if !entry.chapters.contains(chapter.index) {
                entry.chapters.append(chapter.index)
                entry.chapters.sort()
            }
            if let mention = found[name] {
                var tally = entry.tally ?? [:]
                tally[chapter.index] = .init(uses: mention.uses, acts: mention.acts)
                entry.tally = tally
            }
            names[name] = entry
        }
        cache.names = names

        // The narrator needs no line: every recap is told who "I" is. Nor does anyone an
        // earlier book of the series has a line for. The rest are asked about once they
        // matter, and again each time they have been named twice as often as before.
        let narrator = teller
        // People's names say nothing about what someone is. Only the names that act like
        // people count: a book's capitalised terms ("Actor", "Naiad") are found as names too.
        let people = Set(names.filter { $0.value.about != nil || StoryNames.matters(uses: $0.value.total.uses, acts: $0.value.total.acts) }.keys)
            .union(series.names.keys).union([narrator].compactMap { $0 })
        func due(_ name: String) -> Bool {
            guard let entry = names[name], name != narrator, series.names[name] == nil else { return false }
            let total = entry.total
            return StoryNames.matters(uses: total.uses, acts: total.acts)
                && total.uses >= StoryNames.askAgainAfter * (entry.weighed ?? 0)
        }
        let asking = found.keys.filter(due)
            .sorted { a, b in
                let (x, y) = (names[a] ?? .init(), names[b] ?? .init())
                // Someone with no line yet comes before someone whose line is being checked.
                return ((x.about == nil) ? 1 : 0, x.total.acts, b) > ((y.about == nil) ? 1 : 0, y.total.acts, a)
            }
            .prefix(StoryNames.mostPerChapter)
        // Only what has been read up to this chapter, never past it.
        let read = source.chapters.filter { $0.index <= chapter.index }.sorted { $0.index < $1.index }.map(\.text)
        for name in asking {
            try check(id)
            let readings = await Self.readings(about: name, in: read)
            var first: [String] = []
            var second: [String] = []
            if let readings {
                first = try await Recapper.describe(
                    name, excerpt: readings.first, bookTitle: source.bookTitle, narrator: narrator, generate: generate
                )
                try check(id)
                // No second opinion is needed on no opinion.
                if !first.isEmpty {
                    second = try await Recapper.describe(
                        name, excerpt: readings.second, bookTitle: source.bookTitle, narrator: narrator, generate: generate
                    )
                    try check(id)
                }
            }
            var all = cache.names ?? [:]
            var entry = all[name] ?? RecapCache.Name()
            entry.asked = (entry.asked ?? 0) + 1
            entry.weighed = entry.total.uses
            // What was settled before stays; this only adds to it. When the two readings
            // agree on nothing new, nothing changes.
            let claims = StoryNames.settled(
                first, second, evidence: readings?.evidence ?? "", besides: people.union([name]), keeping: entry.claims ?? []
            )
            let before = entry.claims ?? []
            if claims != before, let about = StoryNames.line(claims) {
                // A line from before lines were checked is replaced outright.
                if entry.claims == nil { entry.aboutFrom = chapter.index }
                entry.claims = claims
                entry.claimsFrom = (entry.claimsFrom ?? []) + Array(repeating: chapter.index, count: claims.count - before.count)
                entry.about = about
                entry.aboutFrom = entry.aboutFrom ?? chapter.index
                entry.aboutUses = entry.total.uses
            }
            all[name] = entry
            cache.names = all
            cache.save(bookKey: source.bookKey)
        }

        var indexed = cache.indexed ?? [:]
        indexed[chapter.index] = chapter.length
        cache.indexed = indexed
        cache.save(bookKey: source.bookKey)
    }

    private nonisolated static func names(in text: String) async -> [String: StoryNames.Mention] {
        StoryNames.find(in: text)
    }

    private nonisolated static func present(in text: String, known: Set<String>) async -> [String] {
        known.isEmpty ? [] : StoryNames.present(in: text, known: known)
    }

    private nonisolated static func readings(about name: String, in chapters: [String]) async -> StoryNames.Readings? {
        StoryNames.readings(about: name, in: chapters)
    }

    /// Looks for the narrator's name in the most recent reading.
    private func findNarrator(in source: StorySource, run id: Int) async throws {
        lookedForNarrator = true
        note = "Working out who tells the story\u{2026}"
        let read = source.chapters.reduce(0) { $0 + $1.length }
        var parts: [String] = []
        var size = 0
        for chapter in source.chapters.reversed() {
            parts.insert(chapter.text, at: 0)
            size += chapter.length
            if size >= Narrator.scanCharacters { break }
        }
        let finding = try await Narrator.find(in: parts.joined(separator: "\n"), generate: generate)
        try check(id)
        guard cache.cast?.chosenByReader != true else { return }
        var cast = cache.cast ?? RecapCache.Cast()
        cast.firstPerson = finding.firstPerson
        cast.narrator = finding.narrator
        cast.scanned = read
        cast.tries += 1
        cache.cast = cast
        cache.save(bookKey: source.bookKey)
        publishCast()
    }

    private var narratorDue: Bool {
        guard let source, !lookedForNarrator else { return false }
        let cast = cache.cast ?? RecapCache.Cast()
        let read = source.chapters.reduce(0) { $0 + $1.length }
        return cast.chosenByReader != true && cast.narrator == nil && cast.tries < Narrator.maxTries
            && read >= Narrator.minimumRead && (cast.tries == 0 || read - cast.scanned >= Narrator.lookAgainAfter)
    }

    /// Who the recaps call the narrator: this book's own, else (until the reader says
    /// otherwise) the narrator of the earlier books in the series.
    private var teller: String? {
        if let own = cache.cast?.narrator { return own }
        // The reader said there isn't one, or this book turned out not to be told as "I".
        if cache.cast?.chosenByReader == true || cache.cast?.firstPerson == false { return nil }
        return series.narrator
    }

    private func publishCast() {
        narrator = teller
        firstPerson = cache.cast?.firstPerson ?? (teller != nil)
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

    private func attempt(_ chapter: StorySource.Chapter) -> Attempt {
        Attempt(index: chapter.index, length: chapter.length)
    }

    private func rebuildCards() {
        guard let source else {
            cards = []
            return
        }
        let narrator = teller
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
                    if attempted.contains(attempt(chapter)) {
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
                summary: status.shown.map { RecapText.naming($0.summary, narrator: narrator) },
                hasGaps: status.shown?.hasGaps ?? false,
                state: state
            )
        }
    }
}
