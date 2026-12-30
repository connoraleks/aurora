import AVFoundation
import Foundation
import Observation
import ReaderKit
import UIKit

/// State for one open book: the ReaderKit session, where the reader is, how fast they're
/// going, and the paged controller that shows it.
@MainActor
@Observable
final class ReaderModel {
    enum LoadState {
        case loading
        case ready(BookSession)
        case failed(String)
    }

    let bookId: UUID
    private(set) var loadState: LoadState = .loading
    private(set) var title: String
    private(set) var chapter: String?
    private(set) var percent: Double
    private(set) var tableOfContents: [ReaderTOCItem] = []
    /// Time left in the whole book, at the reader's pace.
    private(set) var bookTimeLeft: TimeInterval?
    /// Page turns left in the chapter named over the page.
    private(set) var chapterPagesLeft: Int?
    /// Where the book opens: the saved position, or the synced percent for a new device.
    private(set) var initialPosition: Position?
    /// The book page shown and the book's page count, estimated from the chapters laid out.
    private(set) var bookPage: Int?
    private(set) var bookPageCount: Int?
    /// The chapter and canonical text on screen, for bookmarks.
    private(set) var visibleText: VisibleText?
    /// This book's bookmarks (and later highlights), once the book is open.
    private(set) var annotations: AnnotationStore?
    /// "Back to page 212" after a jump.
    private(set) var jumpBack = JumpBack<Position>()
    /// A short confirmation after "Set my place here" ("Your place is now Chapter 51").
    var placeNotice: String? { placeSender.notice }
    /// The place before the last "Set my place here", to undo it.
    private(set) var placeUndo = JumpBack<Position>()
    /// Places are sent one at a time, so an undo always lands after the place it takes back.
    @ObservationIgnored private let placeSender = PlaceSender()

    /// A page read later on another device, when the account said so after the book had opened.
    private(set) var placeOffer = JumpBack<ReadingPlace>()

    struct VisibleText: Equatable {
        var chapter: Int
        var range: Range<Int>
    }

    var preferences = ReaderPreferences.load() {
        didSet {
            guard preferences != oldValue else { return }
            preferences.save()
            applyStyle()
            keepAwakeIfNeeded()
            if preferences.prepareRecaps != oldValue.prepareRecaps {
                if preferences.prepareRecaps { prepareRecaps() } else { recaps.pause() }
            }
        }
    }

    private(set) var systemIsDark = false
    /// The light appearance to come back to from the quick dark-pages switch.
    @ObservationIgnored private var lastLightAppearance: ReaderPreferences.Appearance = .paper
    var textStyle: TextStyle { preferences.textStyle() }
    var theme: ReaderTheme { preferences.theme(systemIsDark: systemIsDark) }

    /// The quote sheet, opened by Save Quote in the selection menu.
    var quoteDraft: QuoteDraft?
    /// A passage being shared as a picture, for the share card sheet.
    var quoteCard: QuoteCard.Request?
    /// Why a quote can't be saved from this book (it isn't linked), for an alert.
    var quoteNotice: String?
    /// The highlight whose note is being written (the note sheet is open).
    var noteTarget: Annotation?
    /// The reader's saved quotes from this book, for the list beside the highlights.
    private(set) var quotes: [SavedQuote] = []

    /// What the reader's clubs said on these pages, and saying something back.
    let clubMarks: ClubMarks

    /// Reading along with the audiobook playing in another app.
    let readAlong = ReadAlong(canListen: NarrationEars.canListen)

    @ObservationIgnored weak var controller: PagedReaderController? {
        didSet { readAlong.pages = controller }
    }
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let sessions: SessionLog
    @ObservationIgnored private let syncer: ProgressSyncer?
    @ObservationIgnored private let api: AuroraAPI?
    @ObservationIgnored private var session: BookSession?
    @ObservationIgnored private var lastPosition: Position?
    @ObservationIgnored private var lastInfo: PageInfo?
    @ObservationIgnored private var pace: PaceTracker
    /// Time each page read and what a narrator reads, for the reader's own pages an hour.
    @ObservationIgnored private var pageTimer = PageTimer()
    @ObservationIgnored private var narratorTimer = NarratorTimer()
    @ObservationIgnored private var browsing = BrowsingGuard()
    @ObservationIgnored private var reading: ReadingSession?
    @ObservationIgnored private var lastActivity = Date()
    /// Makes The Story So Far ahead of time, from the pages read so far.
    @ObservationIgnored let recaps = RecapWorker.onDevice()
    /// Where the reader's saved place was when recaps were last brought up to date.
    @ObservationIgnored private var recapMark: Position?
    /// Character counts of whole chapters, for `storySource()`.
    @ObservationIgnored private var storyLengths: [Int: Int] = [:]

    /// Listening ended while the book was closed, with why when there's something to say.
    @ObservationIgnored var onListeningEnded: ((String?) -> Void)?
    /// How far into the book the narrator was, in characters, when that was last saved as the
    /// reader's place with the book closed.
    @ObservationIgnored private var narratedMark: Int?

    /// A new name when the pace went from pages to letters: the old number means nothing now.
    private static let paceKey = "reader.secondsPerCharacter"
    /// A pause this long ends the sitting; the next page turn starts a new one.
    private static let sessionIdleGap: TimeInterval = 10 * 60

    init(book: LocalBook, library: LibraryStore, sessions: SessionLog, api: AuroraAPI?) {
        bookId = book.id
        title = book.title
        chapter = book.chapter
        percent = book.percent
        self.library = library
        self.sessions = sessions
        syncer = api.map { ProgressSyncer(api: $0, library: library, bookId: book.id) }
        self.api = api
        clubMarks = ClubMarks(api: api)
        let saved = UserDefaults.standard.double(forKey: Self.paceKey)
        pace = PaceTracker(secondsPerPosition: saved > 0 ? saved : nil)
    }

    var isLinked: Bool { library.book(id: bookId)?.isLinked ?? false }

    /// The book's cover and author, for the closed book (book mode on a foldable).
    /// The book is closed on its cover (book mode): page changes from re-layouts under the
    /// cover don't start a sitting. Opening it starts one.
    var isBookClosed = false {
        didSet {
            guard oldValue, !isBookClosed, case .ready = loadState else { return }
            touchSession(at: Date())
            pageTimer.start(at: percent, Date())
        }
    }

    var coverImage: UIImage? { library.book(id: bookId).flatMap { library.coverImage(for: $0) } }
    var author: String? { library.book(id: bookId)?.authors.first }
    var shelfEntryId: UUID? { file?.shelfEntryId }
    var file: LocalBook? { library.book(id: bookId) }

    /// The file's own cover at full screen size, for book mode.
    func fullCoverImage() async -> UIImage? {
        guard let book = library.book(id: bookId) else { return nil }
        return await library.fullCoverImage(for: book)
    }

    func load() async {
        guard case .loading = loadState, let book = library.book(id: bookId) else { return }
        // The page read last on another device, asked for while the file opens.
        let place = PlaceSync.shared.ask(book)
        do {
            let document = try await BookOpener.open(book, in: library)
            let session = BookSession(document: document)
            self.session = session
            library.update(bookId) {
                $0.lastOpenedAt = Date()
                if $0.bookKey == nil { $0.bookKey = document.bookKey }
            }
            // The same copy of this book's marks the account sync uses (AnnotationSync), so
            // a change from another device shows on the page without closing the book.
            let marks = AnnotationStore.open(bookKey: library.book(id: bookId)?.bookKey ?? document.bookKey)
            marks.noteBook(library.book(id: bookId)?.auroraBookId)
            marks.onRemoteChange = { [weak self] in self?.controller?.reloadHighlights() }
            annotations = marks
            tableOfContents = ReaderTOCItem.contents(of: document)
            let isPlaceKnown = await place.answersInTime()
            let unopened = library.book(id: bookId) ?? book
            initialPosition = await resolveInitialPosition(book: unopened, session: session)
            loadState = .ready(session)
            keepAwakeIfNeeded()
            setUpReadAlong(session)
            // Measure every chapter (for percentages) without holding up the first page.
            Task {
                await session.prepare()
                refreshProgress()
                shareChapterMap()
                prepareRecaps()
                startClubMarks(session)
                if !isPlaceKnown, let late = await place.place() { offer(late, unopened: unopened) }
            }
        } catch {
            loadState = .failed(ErrorText.reason(error))
        }
    }

    /// Where the book opens: the last page read here, or on another device when that was later
    /// (`PlaceRules`). When progress logged another way is ahead of this file (an audiobook,
    /// say) or was set back by hand, it opens there. Whenever that isn't about the last page
    /// read here, the "Back to" pill offers that one.
    private func resolveInitialPosition(book: LocalBook, session: BookSession) async -> Position {
        let saved = await savedPosition(book: book, session: session)
        let opening = PlaceRules.opening(of: book)
        library.update(bookId) { $0.opened(at: opening) }
        switch opening {
        case .saved:
            return saved
        case .shelf(let target):
            await session.prepare()
            guard let progress = session.progress, abs(target - progress.percent(at: saved)) > 1 else { return saved }
            jumpBack.willJump(from: .init(position: saved, label: "your last page"))
            return progress.position(atPercent: target)
        case .other(let place):
            guard let there = await position(of: place, session: session) else { return saved }
            if PlaceRules.offersWayBack(from: book, to: place) {
                jumpBack.willJump(from: .init(position: saved, label: "your last page here"))
            }
            // This device's place from now on, even if the reader closes the book right away.
            library.update(bookId) {
                $0.lastLocatorJSON = PositionCodec.encode(there)
                $0.percent = place.percent
            }
            return there
        }
    }

    /// A place read on another device, in this copy of the book: the exact page, or about as
    /// far when the page isn't in it.
    private func position(of place: ReadingPlace, session: BookSession) async -> Position? {
        if let index = place.chapterIndex, let offset = place.offset {
            let json = PositionCodec.encode(Position(index: index, offset: offset, href: place.href))
            if let position = PositionCodec.decode(json, in: session.document) { return position }
        }
        await session.prepare()
        return session.progress?.position(atPercent: place.percent)
    }

    /// Saved ReaderKit position → migrated Readium locator → the furthest synced or local
    /// percent → the start of the book.
    private func savedPosition(book: LocalBook, session: BookSession) async -> Position {
        let document = session.document
        if let json = book.lastLocatorJSON {
            if let position = PositionCodec.decode(json, in: document) { return position }
            await session.prepare()
            if let lengths = session.chapterLengths,
               let position = PositionCodec.migrateReadium(json, in: document, chapterLengths: lengths)
            {
                return position
            }
        }
        let percent = max(book.lastSyncedPercent ?? 0, book.percent)
        // At the end without ever being opened here: the file of a book already read (on paper,
        // say) starts at the beginning, not on its last page.
        if percent > 0, percent < 100 {
            await session.prepare()
            if let progress = session.progress { return progress.position(atPercent: percent) }
        }
        return Position(index: 0, offset: 0, href: document.readingOrder.first?.href)
    }

    func positionChanged(_ position: Position, info: PageInfo) {
        let now = Date()
        // Opening a book reports its page too, and that isn't reading on.
        let isOpening = lastPosition == nil
        let moved = lastPosition.map { $0 != position } ?? false
        lastPosition = position
        lastInfo = info
        visibleText = VisibleText(chapter: info.chapter, range: info.visibleText)
        if !info.isJump {
            jumpBack.didTurnPage()
            placeUndo.didTurnPage()
            placeOffer.didTurnPage()
        }
        selectSearchHit(on: info)
        if let progress = session?.progress { percent = progress.percent(at: position) }
        chapter = chapterTitle(for: position) ?? chapter
        updatePages(info, at: position)
        if !isBookClosed { touchSession(at: now) }

        // A peek elsewhere in the book (contents, a link) isn't saved or synced until the
        // reader settles in there; closing the book returns them to their place.
        let readingPercent = library.book(id: bookId)?.percent ?? percent
        let isReading = browsing.record(percent: percent, readingPercent: readingPercent, isJump: info.isJump)
        clubMarks.pageChanged(clubPage(info))
        guard isReading else { return pageTimer.stop() }
        let json = PositionCodec.encode(position)
        let percent = percent
        let chapter = chapter
        let chapterPagesLeft = chapterPagesLeft
        library.update(bookId) {
            $0.lastLocatorJSON = json
            $0.percent = percent
            $0.chapter = chapter
            $0.chapterPagesLeft = chapterPagesLeft
            if moved { $0.placeMoved(now: now) }
        }
        if moved { PlaceSync.shared.changed() }
        // Until every chapter is measured, places are counted within the chapter.
        let isPageRead = info.charactersPerPage.map {
            pace.record(position: session?.progress?.characters(at: position) ?? position.offset, perPage: $0, at: now)
        } ?? false
        updateTimeLeft(at: position)
        // A page laid out again (a new text size) isn't a move.
        if isOpening { pageTimer.start(at: percent, now) }
        // Pages a narrator turns are timed by what they read (`heard`).
        if moved, let read = pageTimer.turned(to: percent, at: now, reading: isPageRead && !info.isJump && !readAlong.isWithAudiobook) {
            syncer?.read(percent: read.percent, seconds: read.seconds, listening: false)
        }
        if let spp = pace.secondsPerPosition { UserDefaults.standard.set(spp, forKey: Self.paceKey) }
        syncer?.positionChanged()
        // A new chapter, or a few pages further on: bring the recaps up to the new place.
        if let mark = recapMark,
           position.index != mark.index || abs(position.offset - mark.offset) >= RecapText.chunkCharacters
        {
            prepareRecaps()
        }
    }

    /// Once every chapter is measured, percentages become exact.
    private func refreshProgress() {
        guard let position = lastPosition, let progress = session?.progress else { return }
        percent = progress.percent(at: position)
        guard !browsing.isBrowsing else { return }
        let percent = percent
        pageTimer.correct(to: percent)
        library.update(bookId) { $0.percent = percent }
    }

    /// The narrator read on: with the page, or without it while the phone is locked or the book
    /// closed. Not while the reader is reading somewhere else by eye.
    private func heard(_ place: Position) {
        guard let progress = session?.progress, progress.total > 0, readAlong.isAway || readAlong.isWithAudiobook else { return narratorTimer.stop() }
        let now = Date()
        guard let read = narratorTimer.heard(to: progress.characters(at: place), at: now, paused: { readAlong.paused(since: $0, until: now) }) else { return }
        // Listening doesn't know the speed: the database works it out from the audiobook's length.
        syncer?.read(percent: Double(read.characters) / Double(progress.total) * 100, seconds: read.seconds, listening: true,
                     speed: readAlong.version == .follow ? readAlong.speed : nil)
    }

    /// Shares where each contents entry starts (as a percent of the text) with the book's
    /// Aurora record, so listeners and paper readers can line up with chapters. Titles and
    /// positions only; the book stays on the phone. Skipped when the book already has a list
    /// measured from an EPUB, and done once per book on this device.
    private func shareChapterMap() {
        guard let api, let session, let progress = session.progress, progress.total > 0,
              let auroraBookId = library.book(id: bookId)?.auroraBookId else { return }
        let key = "chapters.shared.\(auroraBookId.uuidString)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }

        let chapters = textChapters(progress) { session.cachedContent(at: $0)?.anchors[$1] }
        guard chapters.count >= 2 else { return }

        Task {
            do {
                let existing = try await api.chapterLists(bookId: auroraBookId)
                if existing.textSource != "epub" {
                    try await api.shareTextChapters(bookId: auroraBookId, chapters: chapters)
                }
                UserDefaults.standard.set(true, forKey: key)
            } catch {
                // Try again next time the book opens.
            }
        }
    }

    /// Where each contents entry starts, as a percent of the text. `anchor` finds a named place
    /// in a chapter (nil counts as the chapter's start).
    private func textChapters(_ progress: BookProgress, anchor: (Int, String) -> Int?) -> [(title: String, startPercent: Double)] {
        var chapters: [(title: String, startPercent: Double)] = []
        var last = -1.0
        for item in tableOfContents {
            guard let index = item.chapterIndex else { continue }
            let offset = item.fragment.flatMap { anchor(index, $0) } ?? 0
            let percent = min(100, Double(progress.chapterStart(index) + offset) / Double(progress.total) * 100)
            guard percent >= last else { continue }
            chapters.append((item.title, percent))
            last = percent
        }
        return chapters
    }

    // MARK: - Club marks

    private func startClubMarks(_ session: BookSession) {
        if let lastInfo { clubMarks.pageChanged(clubPage(lastInfo)) }
        clubMarks.start(
            session: session, bookId: auroraBookId,
            place: { [weak self] in self?.readingPercent ?? 0 },
            chapters: { [weak self] in
                guard let self, let progress = session.progress, progress.total > 0 else { return [] }
                return textChapters(progress) { session.cachedContent(at: $0)?.anchors[$1] }
            },
            chapterTitle: { [weak self] in self?.chapterTitle(for: $0) },
            pageBefore: { [weak self] in self?.controller?.pageStart(before: $0) },
            redraw: { [weak self] in self?.controller?.reloadClubMarks() }
        )
    }

    private func clubPage(_ info: PageInfo) -> ClubMarks.Page {
        ClubMarks.Page(chapter: info.chapter, text: info.visibleText, pages: info.visiblePages, isBrowsing: browsing.isBrowsing,
                       number: info.bookPage.map { $0 + 1 }, count: info.bookPageCount)
    }

    // MARK: - Reading along

    private func setUpReadAlong(_ session: BookSession) {
        let document = session.document
        readAlong.isBookClosed = { [weak self] in self?.isBookClosed ?? false }
        syncer?.isReadAlong = { [weak self] in self?.readAlong.isWithAudiobook ?? false }
        readAlong.isAudioPlaying = { AVAudioSession.sharedInstance().isOtherAudioPlaying }
        readAlong.onActiveChange = { [weak self] isActive in
            guard let self else { return }
            guard readAlong.isPageClosed else {
                // It ended by itself in another app: nothing else keeps the sitting until they're back.
                if !isActive, readAlong.isAway { flush() } else { keepAwakeIfNeeded() }
                return
            }
            if !isActive { listeningEnded() }
        }
        readAlong.onNarrated = { [weak self] in self?.heard($0) }
        readAlong.onNarratedWithoutPage = { [weak self] in self?.narrated($0) }
        readAlong.book = ReadAlong.Book(
            key: library.book(id: bookId)?.bookKey ?? bookId.uuidString,
            progress: {
                await session.prepare()
                return session.progress
            },
            words: { await ReadAlongBook.words(of: document) },
            times: { [weak self] in await self?.audiobookTimes() },
            makeEar: { [weak self] in
                #if DEBUG
                if RehearsalEar.isAsked { return RehearsalEar { await self?.textAhead() ?? "" } }
                #endif
                return NarrationEars.make { await ReadAlongBook.language(of: document) }
            }
        )
        Task { await checkListening() }
    }

    /// Whether Listening is still switched on, asked when a book opens, when its panel does and
    /// when the app comes back.
    func checkListening() async {
        guard NarrationEars.deviceCanListen else { return }
        readAlong.setCanListen(await ListeningSwitch.refresh())
    }

    /// The audiobook's chapters lined up with this file's own, and its length, from the book's
    /// record. Nil for a book that isn't linked, or offline.
    private func audiobookTimes() async -> (chapters: [Chapters.Chapter], audioSeconds: Int?)? {
        guard let api, let auroraBookId, let session, let progress = session.progress, progress.total > 0,
              var lists = try? await api.chapterLists(bookId: auroraBookId).lists else { return nil }
        // Contents entries part-way through a chapter's file need that file read to be placed.
        let named = Set(tableOfContents.compactMap { $0.fragment == nil ? nil : $0.chapterIndex })
        let anchors = lists.audio.isEmpty ? [:] : await ReadAlongBook.anchors(of: session.document, in: named)
        let mine = textChapters(progress) { anchors[$0]?[$1] }
        if mine.count >= 2 { lists.text = mine.map { .init(title: $0.title, startPercent: $0.startPercent) } }
        return (Chapters.merge(lists), lists.audioSeconds)
    }

    /// Reads along from the top of the page on screen (for anyone who can't tap a line).
    func readAlongFromHere() {
        guard let position = controller?.pageStart else { return }
        _ = readAlong.tapped(line: position)
    }

    // MARK: - Listening with the book closed (`ListeningOn`)

    /// The book was closed. Listening goes on without its page, and then the sitting does too.
    /// False when nothing goes on.
    func pageClosed() -> Bool {
        guard readAlong.pageClosed() else {
            flush()
            return false
        }
        controller = nil
        narratedMark = nil
        save()
        recaps.pause()
        endPresence()
        UIApplication.shared.isIdleTimerDisabled = false
        // Closed on its cover, the book kept no sitting: the narrator is being heard, so it does now.
        isBookClosed = false
        return true
    }

    /// The book is about to open again: at the narrator, not on the page it was closed on.
    func prepareToReopen() {
        guard readAlong.isPageClosed, let session else { return }
        if let place = readAlong.narratedPlace {
            initialPosition = withFile(place)
        } else if let json = library.book(id: bookId)?.lastLocatorJSON,
                  let place = PositionCodec.decode(json, in: session.document)
        {
            initialPosition = place
        }
    }

    /// The book is open again.
    func pageOpened() {
        readAlong.pageOpened()
        library.update(bookId) {
            $0.lastOpenedAt = Date()
            // It opened at the narrator, who is where the reader is.
            $0.opened(at: .saved)
        }
        resume()
    }

    /// The narrator read on with the book closed. The reader's place goes with them about as
    /// often as a page would turn, and a place far from it has to last a few of those first,
    /// as it does on the page (`BrowsingGuard`).
    private func narrated(_ place: Position) {
        guard library.book(id: bookId) != nil else { return readAlong.stop() }
        guard let progress = session?.progress else { return }
        let here = progress.characters(at: place)
        let step = narratedMark.map { abs(here - $0) }
        if let step, step < Self.narratedPage { return }
        narratedMark = here
        let isJump = step.map { $0 > Self.narratedPage * 4 } ?? true
        let now = Date()
        let position = withFile(place)
        percent = progress.percent(at: position)
        chapter = chapterTitle(for: position) ?? chapter
        touchSession(at: now)
        guard browsing.record(percent: percent, readingPercent: readingPercent, isJump: isJump) else { return }
        let percent = percent
        let chapter = chapter
        library.update(bookId) {
            $0.lastLocatorJSON = PositionCodec.encode(position)
            $0.percent = percent
            $0.chapter = chapter
            $0.placeMoved(now: now)
        }
        PlaceSync.shared.changed()
        syncer?.positionChanged()
    }

    /// About a page of a phone, in characters.
    private static let narratedPage = NarratorTimer.page

    private func listeningEnded() {
        flush()
        var reason: String?
        if case .stopped(let why) = readAlong.phase { reason = why }
        onListeningEnded?(reason)
    }

    private func withFile(_ place: Position) -> Position {
        let order = session?.document.readingOrder ?? []
        return Position(index: place.index, offset: place.offset, href: order.indices.contains(place.index) ? order[place.index].href : nil)
    }

    /// Sends the place and keeps the sitting so far, which goes on.
    func save() {
        sendPlace()
        if let reading { sessions.upsert(reading) }
    }

    #if DEBUG
    /// The chapter from the page on screen, for the rehearsal to read out.
    private func textAhead() async -> String {
        guard let session, let position = lastPosition ?? initialPosition else { return "" }
        let content = await session.content(at: position.index)
        let text = content.canonicalText as NSString
        return content.blocks.map(\.canonicalRange).compactMap { range in
            let from = max(range.location, position.offset)
            guard from < NSMaxRange(range), NSMaxRange(range) <= text.length else { return nil }
            return text.substring(with: NSRange(location: from, length: NSMaxRange(range) - from))
        }.joined(separator: " ")
    }
    #endif

    /// Sends any unsynced position and closes the sitting (on close or backgrounding, or
    /// folding the phone in book mode). Returns the sitting it closed.
    @discardableResult
    func flush() -> ReadingSession? {
        sendPlace()
        pageTimer.stop()
        let sitting = endSession()
        endPresence()
        recaps.pause()
        UIApplication.shared.isIdleTimerDisabled = false
        return sitting
    }

    private func sendPlace() {
        syncer?.positionChanged(force: true)
        PlaceSync.shared.closing()
        // The audiobook of this book on the phone picks up here next time.
        library.handOver(from: bookId)
    }

    /// The screen stays on while the setting says so, or while reading along with an audiobook.
    private func keepAwakeIfNeeded() {
        UIApplication.shared.isIdleTimerDisabled = preferences.keepAwake || readAlong.keepsScreenOn
    }

    /// Resumes keep-awake when the app comes back to the foreground.
    func resume() {
        if case .ready = loadState {
            if !browsing.isBrowsing { pageTimer.start(at: percent, Date()) }
            keepAwakeIfNeeded()
            Task { await checkListening() }
        }
        clubMarks.resume()
        pingPresence()
        prepareRecaps()
    }

    // MARK: - The Story So Far

    /// Recaps the chapters read so far in the background, so The Story So Far is ready when
    /// it's opened. Like the sheet, it works from `storySource()`: the saved place, never a
    /// page the reader is only peeking at.
    func prepareRecaps() {
        guard session != nil else { return }
        recapMark = lastPosition ?? initialPosition
        guard preferences.prepareRecaps, StorySoFar.isSupportedDevice,
              case .available = StorySoFar.availability else { return }
        Task {
            guard let source = await storySource() else { return }
            recaps.refresh(source, eager: false)
        }
    }

    /// The book's text up to the saved reading position, for on-device recaps. Uses where
    /// the reader settled (not a page they're only peeking at after a jump), so it can't
    /// include anything ahead of them.
    func storySource() async -> StorySource? {
        guard let session else { return nil }
        await session.prepare()
        guard let progress = session.progress else { return nil }
        let readPercent = min(library.book(id: bookId)?.percent ?? percent, 100)
        let limit = readPercent >= 100
            ? Position(index: max(0, session.chapterCount - 1), offset: Int.max)
            : progress.position(atPercent: readPercent)
        var chapters: [StorySource.Chapter] = []
        let contentsTitles = tableOfContents.map(\.title)
        for index in 0 ... min(limit.index, session.chapterCount - 1) {
            let content = await session.content(at: index)
            var text = content.canonicalText
            let complete = index < limit.index || readPercent >= 100
            if !complete {
                let utf16 = text.utf16
                let end = utf16.index(utf16.startIndex, offsetBy: min(max(0, limit.offset), utf16.count))
                text = String(text[..<end])
            }
            let title = chapterTitle(for: Position(index: index, offset: 0)) ?? content.title ?? "Chapter \(index + 1)"
            // The copyright page, contents and the like aren't recapped; a contents page
            // lists chapters still ahead. Judged by the title the section has itself, not
            // one carried over from the entry before it.
            let ownTitle = tableOfContents.first { $0.chapterIndex == index }?.title ?? content.title ?? ""
            let section = StoryMatter.Section(
                title: ownTitle,
                text: text,
                landmarks: session.document.landmarks(at: index).map { (type: $0.type, atStart: $0.fragment == nil) },
                linear: session.document.readingOrder.indices.contains(index) ? session.document.readingOrder[index].linear : true,
                contents: contentsTitles
            )
            guard StoryMatter.isStory(section) else { continue }
            // Counting a whole book's characters is slow enough to drop a frame of a page
            // turn, and this runs as the reader reads: count each finished chapter once.
            let length = complete ? storyLengths[index] ?? text.count : text.count
            if complete { storyLengths[index] = length }
            chapters.append(.init(index: index, title: title, text: text, complete: complete, length: length))
        }
        let label: String
        if let bookPageCount, bookPageCount > 0 {
            let pages = max(1, Int((Double(bookPageCount) * readPercent / 100).rounded()))
            label = "Only from the \(pages) page\(pages == 1 ? "" : "s") you've read"
        } else {
            label = "Only from the \(Percent.whole(readPercent))% you've read"
        }
        let earlier = library.book(id: bookId).map { library.earlierInSeries(than: $0) } ?? []
        return StorySource(
            bookKey: library.book(id: bookId)?.bookKey ?? session.document.bookKey,
            bookTitle: title,
            chapters: chapters,
            readPercent: readPercent,
            limitLabel: label,
            earlierBooks: earlier.compactMap { book in book.bookKey.map { StorySource.EarlierBook(bookKey: $0, title: book.title) } }
        )
    }

    // MARK: - Reading now

    /// The Aurora book this file is linked to; presence is only shared for linked books.
    private var presenceBookId: UUID? { library.book(id: bookId)?.auroraBookId }

    /// While the reader is on screen, tells friends "reading now" every couple of minutes
    /// (they see a green ring on your picture). Ends when the view goes away.
    func keepPresence() async {
        guard api != nil, presenceBookId != nil else { return }
        while !Task.isCancelled {
            if UIApplication.shared.applicationState == .active { pingPresence() }
            try? await Task.sleep(for: .seconds(ReadingNow.heartbeatSeconds))
        }
    }

    private func pingPresence() {
        guard let api, let id = presenceBookId else { return }
        Task { try? await api.setReadingNow(bookId: id) }
    }

    private func endPresence() {
        guard let api, presenceBookId != nil else { return }
        Task { try? await api.setReadingNow(bookId: nil) }
    }

    // MARK: - Jumps, scrubbing and bookmarks

    /// Called by the page controller just before any jump, while the reader is still here.
    func willJump() {
        guard let position = lastPosition else { return }
        let label = bookPage.map { "page \($0 + 1)" } ?? chapter ?? "where you were"
        jumpBack.willJump(from: .init(position: position, label: label))
    }

    /// Returns to the place before the last jump (which then offers the way back again).
    func goBack() {
        guard let place = jumpBack.place else { return }
        controller?.go(to: place.position, animated: false)
    }

    func dismissJumpBack() { jumpBack.clear() }

    /// Offers the page read on another device, over the page the book opened on.
    func offer(_ place: ReadingPlace, unopened: LocalBook) {
        guard PlaceRules.offersLate(place, for: unopened) else { return }
        let page = bookPageCount.flatMap { $0 > 0 ? "page \(min($0, Int(place.percent / 100 * Double($0)) + 1))" : nil }
        placeOffer.willJump(from: .init(position: place, label: page ?? Percent.text(place.percent)))
    }

    /// Turns to the page read on another device, which is this device's place from now on. The
    /// page left behind gets the "Back to" pill.
    func takePlaceOffer() async {
        guard let place = placeOffer.place?.position, let session else { return }
        placeOffer.clear()
        guard let there = await position(of: place, session: session) else { return }
        library.update(bookId) {
            $0.lastLocatorJSON = PositionCodec.encode(there)
            $0.went(to: place)
        }
        PlaceSync.shared.changed()
        controller?.go(to: there, animated: false)
    }

    func dismissPlaceOffer() { placeOffer.clear() }

    /// Makes the page on screen the reader's place, even when it's behind where they were:
    /// saved here, and sent to their shelf, spoiler gate and clubs. Progress otherwise only
    /// moves forward on its own, so this is how a reader who got marked too far along (or
    /// peeked ahead) moves back.
    func setPlaceHere() {
        guard let position = lastPosition else { return }
        let old = library.book(id: bookId)
        makePlace(position, chapter: chapter)
        // One tap moves the place, so a stray one needs a way back.
        guard let old, let json = old.lastLocatorJSON, let session,
              let was = PositionCodec.decode(json, in: session.document) else { return placeUndo.clear() }
        placeUndo.placeMoved(from: .init(position: was, label: Percent.text(old.percent)),
                             percent: old.percent, to: percent)
    }

    /// Takes back "Set my place here": the old place is the reader's place again, here and on
    /// their shelf, and the book turns to it.
    func undoSetPlace() {
        guard let old = placeUndo.place else { return }
        placeUndo.clear()
        controller?.go(to: old.position, animated: false)
        makePlace(old.position, chapter: chapterTitle(for: old.position))
    }

    func dismissPlaceUndo() { placeUndo.clear() }

    private func makePlace(_ position: Position, chapter: String?) {
        if let progress = session?.progress { percent = progress.percent(at: position) }
        browsing = BrowsingGuard()
        jumpBack.clear()
        let json = PositionCodec.encode(position)
        let percent = percent
        library.update(bookId) {
            $0.lastLocatorJSON = json
            $0.percent = percent
            $0.chapter = chapter
            $0.opened(at: .saved)
            $0.placeMoved()
        }
        PlaceSync.shared.changed()
        // The place may have moved back: recaps must stop at the new place too.
        prepareRecaps()
        placeSender.send(chapter ?? Percent.text(percent), with: syncer)
    }

    /// Where `percent` of the way through the book is, once every chapter is measured.
    func position(atPercent percent: Double) -> Position? {
        session?.progress?.position(atPercent: percent)
    }

    /// The chapter and estimated page at a point on the scrubber.
    func scrubPreview(atPercent percent: Double) -> (chapter: String?, page: String?) {
        guard let position = position(atPercent: percent) else { return (nil, nil) }
        var page: String?
        if let count = bookPageCount, count > 0 {
            let number = min(count, Int(percent / 100 * Double(count)) + 1)
            page = "Page \(number) of \(count)"
        }
        return (chapterTitle(for: position), page)
    }

    func scrub(toPercent percent: Double) {
        guard var position = position(atPercent: percent) else { return }
        position.href = session?.document.readingOrder[position.index].href
        controller?.go(to: position, animated: false)
    }

    /// Where each top-level chapter starts, 0...1 through the book, for the scrubber's ticks.
    var chapterTicks: [Double] {
        guard let progress = session?.progress, progress.total > 0 else { return [] }
        let starts = Set(tableOfContents.filter { $0.depth == 0 }.compactMap(\.chapterIndex))
        return starts.sorted().compactMap { index in
            let fraction = Double(progress.chapterStart(index)) / Double(progress.total)
            return fraction > 0.001 && fraction < 0.999 ? fraction : nil
        }
    }

    /// How much of each contents entry is read, and which entry the reader is in.
    func contentsProgress() -> (fractions: [Double], current: Int?) {
        guard let session, let progress = session.progress, let position = lastPosition else {
            return (Array(repeating: 0, count: tableOfContents.count), nil)
        }
        var previous = 0
        let starts = tableOfContents.map { item -> Int in
            guard let index = item.chapterIndex else { return previous }
            let offset = item.fragment.flatMap { session.cachedContent(at: index)?.anchors[$0] } ?? 0
            previous = progress.chapterStart(index) + offset
            return previous
        }
        let current = progress.characters(at: position)
        return (
            ContentsProgress.fractions(starts: starts, total: progress.total, current: current),
            ContentsProgress.currentEntry(starts: starts, current: current)
        )
    }

    var bookmarks: [Annotation] { annotations?.bookmarks ?? [] }

    /// The bookmarks on the page (or spread) on screen.
    var visibleBookmarks: [Annotation] {
        guard let annotations, let visibleText else { return [] }
        return annotations.bookmarks(inChapter: visibleText.chapter, text: visibleText.range)
    }

    var isBookmarked: Bool { !visibleBookmarks.isEmpty }

    /// Bookmarks the page on screen, or removes its bookmarks.
    func toggleBookmark() {
        guard let annotations, let visibleText, !visibleText.range.isEmpty else { return }
        let existing = visibleBookmarks
        if !existing.isEmpty {
            annotations.remove(ids: Set(existing.map(\.id)))
            return
        }
        let href = session?.document.readingOrder[visibleText.chapter].href
        let position = Position(index: visibleText.chapter, offset: visibleText.range.lowerBound, href: href)
        let now = Date()
        annotations.add(Annotation(
            id: UUID(), kind: .bookmark, position: position, length: 0, colour: nil,
            excerpt: excerpt(at: position), note: nil, chapterTitle: chapter, createdAt: now, updatedAt: now
        ))
    }

    // MARK: - Saved words

    /// The word being looked up, for the word sheet.
    var pickedWord: PickedWord?

    var savedWords: [Annotation] { annotations?.words ?? [] }

    func savedEntry(for word: String) -> Annotation? { annotations?.savedWord(word) }

    func saveWord(_ picked: PickedWord) {
        guard let annotations, annotations.savedWord(picked.word) == nil else { return }
        let order = session?.document.readingOrder ?? []
        let href = order.indices.contains(picked.chapter) ? order[picked.chapter].href : nil
        let position = Position(index: picked.chapter, offset: picked.offset, href: href)
        let now = Date()
        annotations.add(Annotation(
            id: UUID(), kind: .word, position: position, length: picked.length, colour: nil,
            excerpt: picked.word, note: nil, chapterTitle: chapterTitle(for: position),
            createdAt: now, updatedAt: now, context: picked.sentence, bookTitle: title
        ))
    }

    func go(to bookmark: Annotation) {
        controller?.go(to: bookmark.position, animated: false)
    }

    func remove(_ bookmarks: [Annotation]) {
        annotations?.remove(ids: Set(bookmarks.map(\.id)))
        if bookmarks.contains(where: { $0.kind == .highlight }) { controller?.reloadHighlights() }
    }

    // MARK: - Highlights

    /// This book's highlights, in reading order.
    var highlights: [Annotation] { annotations?.highlights ?? [] }

    /// A chapter's highlights as its pages draw them.
    func highlightSpans(inChapter chapter: Int) -> [HighlightSpan] {
        (annotations?.highlights(inChapter: chapter) ?? []).map { mark in
            HighlightSpan(
                id: mark.id,
                range: NSRange(location: mark.position.offset, length: mark.length),
                colour: highlightColour(of: mark)
            )
        }
    }

    /// What the reader picked from the selection menu.
    func perform(_ action: SelectionAction) {
        switch action {
        case .highlight(let selected, let colour):
            addHighlight(selected, colour: colour)
        case .unhighlight(let selected):
            Haptics.tap()
            annotations?.apply(clearing(selected))
        case .resize(let id, let selected):
            let marks = annotations?.highlights(inChapter: selected.chapter) ?? []
            guard let mark = marks.first(where: { $0.id == id }) else { return }
            annotations?.apply(HighlightEdit.resize(
                mark, to: NSRange(location: selected.offset, length: selected.length), words: selected.text,
                among: marks, in: chapterText(selected.chapter)
            ))
        case .recolour(let ids, let colour):
            HighlightColour.lastUsed = colour
            for id in ids { annotations?.update(id: id) { $0.colour = colour.rawValue } }
        case .note(let id):
            // Opens the note sheet; the highlight itself is untouched.
            noteTarget = annotations?.annotations.first { $0.id == id }
            return
        case .saveQuote(let selected):
            // Opens the quote sheet; the page's highlights are untouched.
            quoteDraft = makeQuoteDraft(for: selected)
            return
        case .react(let selected, let kind):
            clubMarks.react(kind, to: selected)
            return
        case .comment(let selected):
            clubMarks.comment(on: selected)
            return
        case .shareCard(let selected):
            quoteCard = QuoteCard.Request(body: QuoteCopy.clean(selected.text), title: title, author: author, bookId: auroraBookId)
            return
        }
        controller?.reloadHighlights()
    }

    /// The highlights these words are in, when every one of them is highlighted already.
    func highlighted(_ selected: SelectedText) -> HighlightedWords? {
        let range = NSRange(location: selected.offset, length: selected.length)
        let marks = (annotations?.highlights(inChapter: selected.chapter) ?? [])
            .filter { NSIntersectionRange(HighlightEdit.range(of: $0), range).length > 0 }
        guard HighlightEdit.covers(range, with: marks.map(HighlightEdit.range(of:)), in: chapterText(selected.chapter)) else { return nil }
        let colours = Set(marks.map(highlightColour(of:)))
        return HighlightedWords(
            ids: marks.map(\.id), colour: colours.count == 1 ? colours.first : nil,
            hasNote: marks.contains { $0.note?.isEmpty == false }
        )
    }

    /// Whether taking the highlight off these words deletes a note the reader wrote.
    func losesNote(_ selected: SelectedText) -> Bool { clearing(selected).losesNote }

    /// The color a highlight is drawn in: yellow for one this version doesn't know.
    private func highlightColour(of mark: Annotation) -> HighlightColour {
        mark.colour.flatMap(HighlightColour.init) ?? .yellow
    }

    private func clearing(_ selected: SelectedText) -> HighlightEdit.Change {
        HighlightEdit.clear(
            NSRange(location: selected.offset, length: selected.length),
            from: annotations?.highlights(inChapter: selected.chapter) ?? [],
            in: chapterText(selected.chapter)
        )
    }

    /// A chapter's text, which highlights' places count along.
    private func chapterText(_ chapter: Int) -> NSString? {
        session?.cachedContent(at: chapter)?.canonicalText as NSString?
    }

    /// Highlights a passage. Highlights it overlaps or touches become part of it, so the
    /// same words are never highlighted twice.
    private func addHighlight(_ selected: SelectedText, colour: HighlightColour) {
        guard let annotations, selected.length > 0 else { return }
        Haptics.tap()
        let existing = annotations.highlights(inChapter: selected.chapter)
        let merged = SelectionMath.merged(
            NSRange(location: selected.offset, length: selected.length),
            with: existing.map(HighlightEdit.range(of:))
        )
        let range = merged.range
        let absorbed = merged.absorbed.map { existing[$0] }
        var text = selected.text
        if !absorbed.isEmpty, let canonical = chapterText(selected.chapter), NSMaxRange(range) <= canonical.length {
            text = QuoteText.clean(canonical.substring(with: range))
        }
        let order = session?.document.readingOrder ?? []
        let href = order.indices.contains(selected.chapter) ? order[selected.chapter].href : nil
        let position = Position(index: selected.chapter, offset: range.location, href: href)
        let now = Date()
        annotations.replace(ids: Set(absorbed.map(\.id)), with: Annotation(
            id: UUID(), kind: .highlight, position: position, length: range.length, colour: colour.rawValue,
            excerpt: text, note: HighlightEdit.note(joining: absorbed), chapterTitle: chapterTitle(for: position),
            createdAt: absorbed.map(\.createdAt).min() ?? now, updatedAt: now, bookTitle: title
        ))
    }

    /// Adds, changes or clears (nil) the note on a highlight.
    func saveNote(_ note: String?, for id: UUID) {
        annotations?.update(id: id) { $0.note = note }
    }

    /// A highlight as a quote to share or copy: in quotation marks, with author and title.
    func quote(_ highlight: Annotation) -> String {
        QuoteText.quote(highlight.excerpt, title: title, author: author)
    }

    // MARK: - Saved quotes

    /// The book's id on Book Worms, once this file is linked to the reader's library.
    var auroraBookId: UUID? { library.book(id: bookId)?.auroraBookId }

    /// Quotes are saved to the reader's account, so the book has to be in their library.
    var canSaveQuotes: Bool { api != nil && auroraBookId != nil }
    var quoteAPI: AuroraAPI? { api }

    /// A passage on its way to being a saved quote: its words, and where it ends in the
    /// book (so friends are only shown it once they have read all of it). Nil, with a notice
    /// for the reader, when the book isn't linked to their library.
    func makeQuoteDraft(for selected: SelectedText) -> QuoteDraft? {
        guard api != nil, let auroraBookId else {
            quoteNotice = api == nil
                ? "Sign in to Book Worms to save quotes."
                : "Link this book to your Book Worms library to save quotes from it. Highlights still work."
            return nil
        }
        let order = session?.document.readingOrder ?? []
        let href = order.indices.contains(selected.chapter) ? order[selected.chapter].href : nil
        let start = Position(index: selected.chapter, offset: selected.offset, href: href)
        let end = Position(index: selected.chapter, offset: selected.offset + selected.length)
        let at = session?.progress?.percent(at: end) ?? percent
        return QuoteDraft(
            bookId: auroraBookId, bookTitle: title, body: QuoteCopy.clean(selected.text),
            percent: QuoteCopy.readerPercent(atEnd: at), placeLabel: chapterTitle(for: start), source: "reader"
        )
    }

    /// The same for a highlight already on the page.
    func makeQuoteDraft(for highlight: Annotation) -> QuoteDraft? {
        makeQuoteDraft(for: SelectedText(
            chapter: highlight.position.index, offset: highlight.position.offset,
            length: highlight.length, text: highlight.excerpt
        ))
    }

    /// A saved quote, to change from the reader's list.
    func makeQuoteDraft(editing quote: SavedQuote) -> QuoteDraft {
        QuoteDraft.editing(quote, title: title, totalPages: nil)
    }

    /// The reader's quotes from this book, in reading order.
    func loadQuotes() async {
        guard let api, let auroraBookId else { return }
        if let mine = try? await api.myQuotes(bookId: auroraBookId) { quotes = mine }
    }

    func go(to quote: SavedQuote) {
        guard let percent = quote.percent else { return }
        scrub(toPercent: percent)
    }

    func delete(_ quote: SavedQuote) {
        guard let api else { return }
        quotes.removeAll { $0.id == quote.id }
        Task {
            try? await api.deleteQuote(id: quote.id)
            await loadQuotes()
        }
    }

    /// About the first fifteen words from `position`, on one line.
    private func excerpt(at position: Position) -> String {
        guard let text = session?.cachedContent(at: position.index)?.canonicalText as NSString? else { return "" }
        let start = min(max(0, position.offset), text.length)
        let piece = text.substring(with: NSRange(location: start, length: min(240, text.length - start)))
        let words = piece.split(whereSeparator: \.isWhitespace)
        let head = words.prefix(15).joined(separator: " ")
        return words.count > 15 ? head + "…" : head
    }

    // MARK: - Search

    /// A search result the reader picked: selected once its page is showing.
    @ObservationIgnored private var searchHit: BookSearch.Hit?

    /// Where a search result is, for the results list.
    struct SearchPlace {
        /// "Page 212", else "34%" until page numbers can be estimated.
        var label: String
        var percent: Double?
    }

    /// How far the reader has read (their saved place, not a page they're peeking at).
    var readingPercent: Double { library.book(id: bookId)?.percent ?? percent }

    func searchChapterTitle(for hit: BookSearch.Hit) -> String {
        chapterTitle(for: Position(index: hit.chapter, offset: hit.offset))
            ?? session?.cachedContent(at: hit.chapter)?.title.map(Chapters.name)
            ?? "Chapter \(hit.chapter + 1)"
    }

    func searchPlace(for hit: BookSearch.Hit) -> SearchPlace {
        guard let progress = session?.progress else { return SearchPlace(label: "", percent: nil) }
        let percent = progress.percent(at: Position(index: hit.chapter, offset: hit.offset))
        if let count = bookPageCount, count > 0 {
            return SearchPlace(label: "Page \(min(count, Int(percent / 100 * Double(count)) + 1))", percent: percent)
        }
        return SearchPlace(label: Percent.text(percent), percent: percent)
    }

    /// Goes to a search result (a jump, so "Back to page…" returns) and selects the words.
    func show(_ hit: BookSearch.Hit) {
        guard let order = session?.document.readingOrder, order.indices.contains(hit.chapter) else { return }
        searchHit = hit
        controller?.go(to: Position(index: hit.chapter, offset: hit.offset, href: order[hit.chapter].href), animated: false)
    }

    /// The jump to a search result landed: select the words found, as Apple Books does.
    private func selectSearchHit(on info: PageInfo) {
        guard let hit = searchHit else { return }
        searchHit = nil
        guard info.isJump, info.chapter == hit.chapter, info.visibleText.contains(hit.offset) else { return }
        let words = PickedWord(word: hit.match, sentence: "", chapter: hit.chapter, offset: hit.offset,
                               length: hit.length, rectInView: .zero)
        // The page has only just been put up; select once it's in the window.
        DispatchQueue.main.async { [weak self] in self?.controller?.select(words) }
    }

    func go(to item: ReaderTOCItem) {
        guard let session else { return }
        Task {
            if let position = await session.position(forLink: item.link) {
                controller?.go(to: position, animated: false)
            }
        }
    }

    /// The reader's quick light/dark switch: dark pages go to Night; light pages go back to the
    /// light look the reader had before (Paper, Sepia or Auto), or Paper.
    func toggleDarkPages() {
        if theme.isDark {
            let back = lastLightAppearance
            preferences.appearance = back == .system && systemIsDark ? .paper : back
        } else {
            lastLightAppearance = preferences.appearance
            preferences.appearance = .night
        }
    }

    func setSystemAppearance(isDark: Bool) {
        guard isDark != systemIsDark else { return }
        systemIsDark = isDark
        applyStyle()
    }

    private func applyStyle() {
        controller?.apply(style: textStyle, theme: theme)
        controller?.apply(pageTurn: preferences.pageTurn, allowsSpreads: preferences.spreads)
    }

    // MARK: - Chapter and pages

    /// The last contents entry at or before the position, else the chapter's own heading.
    private func chapterTitle(for position: Position) -> String? {
        guard let session else { return nil }
        var best: String?
        for item in tableOfContents {
            guard let index = item.chapterIndex, index <= position.index else { continue }
            if index < position.index {
                best = item.title
            } else {
                let offset = item.fragment.flatMap { session.cachedContent(at: index)?.anchors[$0] } ?? 0
                if offset <= position.offset { best = item.title }
            }
        }
        return best ?? session.cachedContent(at: position.index)?.title.map(Chapters.name)
    }

    /// The line over a page of text that starts at `start`, where the screen has room for
    /// one: the chapter there, or the book's title on the page a chapter opens on (the
    /// chapter differs from the one where the page before starts, or there is no page before).
    func runningTitle(at start: Position, before previous: Position?) -> String {
        let chapter = chapterTitle(for: start)
        let opens = previous.map { chapterTitle(for: $0) != chapter } ?? true
        return RunningTitle.text(book: title, chapter: chapter, opensChapter: opens)
    }

    private func updatePages(_ info: PageInfo, at position: Position) {
        chapterPagesLeft = ReaderPagesLeft.inChapter(
            lastShown: info.pageInChapter + info.visiblePages - 1,
            pageCount: info.chapterPageCount,
            nextChapterStart: nextChapterStart(after: position),
            page: info.layout.map { layout in { layout.page(containingCanonical: $0) } }
        )
        bookPage = info.bookPage
        bookPageCount = info.bookPageCount
        updateTimeLeft(at: position)
    }

    /// By the text left, not the pages: turning the phone changes how many pages that is, never
    /// how long it takes to read.
    private func updateTimeLeft(at position: Position) {
        bookTimeLeft = session?.progress.flatMap { pace.timeLeft(positions: max(0, $0.total - $0.characters(at: position))) }
    }

    /// Where the next contents entry starts in the file being read, for a file that holds
    /// several chapters. Nil when this chapter runs to the end of its file.
    private func nextChapterStart(after position: Position) -> Int? {
        guard let anchors = session?.cachedContent(at: position.index)?.anchors else { return nil }
        return tableOfContents
            .filter { $0.chapterIndex == position.index }
            .compactMap { $0.fragment.flatMap { anchors[$0] } }
            .filter { $0 > position.offset }
            .min()
    }

    // MARK: - Sessions

    private func touchSession(at now: Date) {
        if let current = reading, now.timeIntervalSince(lastActivity) > Self.sessionIdleGap {
            sessions.upsert(current)
            reading = nil
        }
        let paused = readAlong.paused(since: lastActivity, until: now)
        lastActivity = now
        if var current = reading {
            current.goesOn(to: now, percent: percent, paused: paused)
            reading = current
        } else {
            reading = ReadingSession(id: UUID(), bookId: bookId, startedAt: now, endedAt: now, startPercent: percent, endPercent: percent)
        }
    }

    @discardableResult
    private func endSession() -> ReadingSession? {
        guard var current = reading else { return nil }
        let now = Date()
        current.ends(at: now, lastActivity: lastActivity, percent: percent,
                     paused: readAlong.paused(since: lastActivity, until: now, withCurrent: true))
        sessions.upsert(current)
        reading = nil
        return current
    }
}

/// A flattened table-of-contents row with its nesting depth.
struct ReaderTOCItem: Identifiable {
    let id = UUID()
    var title: String
    let depth: Int
    /// Package path with an optional `#fragment`, resolved to a position when tapped.
    let link: String
    /// Reading-order index of the entry's file, when it's in the spine.
    let chapterIndex: Int?
    let fragment: String?

    /// A book's contents, with a chapter called only "I" or "12" named "Chapter I" (`Chapters.names`).
    /// Every chapter name the reader shows, saves or shares comes from here.
    static func contents(of document: EPUBDocument) -> [ReaderTOCItem] {
        var items = flatten(document.tableOfContents, in: document)
        for (i, name) in Chapters.names(items.map(\.title)).enumerated() { items[i].title = name }
        return items
    }

    private static func flatten(_ entries: [TOCEntry], in document: EPUBDocument, depth: Int = 0) -> [ReaderTOCItem] {
        entries.flatMap { entry -> [ReaderTOCItem] in
            let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let link = entry.fragment.map { "\(entry.href)#\($0)" } ?? entry.href
            let row = title.isEmpty || entry.href.isEmpty
                ? []
                : [ReaderTOCItem(title: title, depth: depth, link: link, chapterIndex: document.index(ofHref: entry.href), fragment: entry.fragment)]
            return row + flatten(entry.children, in: document, depth: depth + 1)
        }
    }
}

extension ReaderModel: OpenPages {
    var isReady: Bool { if case .ready = loadState { true } else { false } }
    var coverPage: Int? { bookPage }
    var coverPageCount: Int? { bookPageCount }
    var closesOnFold: Bool { preferences.bookMode }
    var jumpBackTitle: String? { jumpBack.title }
    var placeUndoTitle: String? { placeUndo.undoTitle }
    var placeOfferTitle: String? { placeOffer.offerTitle }
    func goToPlaceOffer() { Task { await takePlaceOffer() } }
    /// The sitting ends when the page goes away (`ListeningOn.pageClosed`), unless Listening goes on.
    func leavePage() { save() }
    func leaveCover() {}
}
