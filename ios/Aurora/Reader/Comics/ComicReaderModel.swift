import Foundation
import Observation
import ReaderKit
import UIKit

/// How many pages show at once.
enum ComicSpreadMode: String, CaseIterable, Identifiable {
    /// Two side by side when the screen is wider than tall (landscape, the unfolded Duo).
    case auto
    case single
    case double

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: "Auto"
        case .single: "One page"
        case .double: "Two pages"
        }
    }
}

/// The comic reader's settings, shared by every comic on this phone (the reading
/// direction is per comic, on `LocalComic`).
struct ComicPreferences: Equatable {
    var spreadMode: ComicSpreadMode = .auto
    /// Trim plain white or black margins so the art fills the screen.
    var cropBorders = false
    /// Show the cover alone, so later pages pair the way the printed comic does.
    var coverAlone = true
    var keepAwake = true
    /// Read one panel at a time: taps step through a page's panels where they can be
    /// found, and the page shows whole where they can't.
    var panelView = false
    /// On a foldable: opening folded shows the cover, unfolding opens it, folding closes it.
    var bookMode = true

    private static let key = "comicReader.preferences"

    static func load() -> ComicPreferences {
        var prefs = ComicPreferences()
        guard let dict = UserDefaults.standard.dictionary(forKey: key) else { return prefs }
        if let raw = dict["spreadMode"] as? String, let mode = ComicSpreadMode(rawValue: raw) { prefs.spreadMode = mode }
        if let crop = dict["cropBorders"] as? Bool { prefs.cropBorders = crop }
        if let cover = dict["coverAlone"] as? Bool { prefs.coverAlone = cover }
        if let awake = dict["keepAwake"] as? Bool { prefs.keepAwake = awake }
        if let panels = dict["panelView"] as? Bool { prefs.panelView = panels }
        if let bookMode = dict["bookMode"] as? Bool { prefs.bookMode = bookMode }
        return prefs
    }

    func save() {
        UserDefaults.standard.set([
            "spreadMode": spreadMode.rawValue,
            "cropBorders": cropBorders,
            "coverAlone": coverAlone,
            "keepAwake": keepAwake,
            "panelView": panelView,
            "bookMode": bookMode,
        ], forKey: Self.key)
    }
}

/// State for one open comic: the file, the page showing, how pages pair up, and the
/// same progress syncing, reading sessions and "reading now" as the book reader.
@MainActor
@Observable
final class ComicReaderModel {
    enum LoadState {
        case loading
        case ready(ComicDocument)
        case failed(String)
    }

    let bookId: UUID
    private(set) var loadState: LoadState = .loading
    private(set) var title: String
    /// The page showing (0-based); with two pages showing, the later one.
    private(set) var page: Int
    private(set) var pageCount: Int
    private(set) var spreads: [[Int]] = []
    private(set) var rightToLeft: Bool
    /// Vertical scroll: pages stacked in one long strip instead of turned one at a time.
    private(set) var vertical: Bool
    /// The next issue of this series on the phone, offered after the last page.
    private(set) var nextUp: LocalBook?
    /// After a jump (slider, thumbnails): the page the reader left, for "Back to page 12".
    /// Forgotten after a few page turns, as in the book reader.
    private(set) var jumpBack = JumpBack<Int>()
    /// A short confirmation after "Set my place here" ("Your place is now page 12").
    var placeNotice: String? { placeSender.notice }
    /// The place before the last "Set my place here", to undo it.
    private(set) var placeUndo = JumpBack<Int>()
    /// A page read later on another device, when the account said so after the comic had opened.
    private(set) var placeOffer = JumpBack<ReadingPlace>()
    /// Time left in this issue at the reader's pace, once it's known.
    private(set) var timeLeft: TimeInterval?
    /// Bookmarked pages, in order.
    private(set) var bookmarks: [Int]
    /// Closed on its cover (book mode): page changes under the cover don't start a sitting.
    /// Opening it starts one.
    var isBookClosed = false {
        didSet { if oldValue, !isBookClosed, case .ready = loadState { touchSession(at: Date()) } }
    }
    var preferences = ComicPreferences.load() {
        didSet {
            preferences.save()
            UIApplication.shared.isIdleTimerDisabled = preferences.keepAwake
            relayout()
        }
    }

    /// The reader's screen size, to decide Auto's one or two pages.
    @ObservationIgnored private var viewSize: CGSize = .zero
    @ObservationIgnored private var widePages: Set<Int> = []
    @ObservationIgnored private(set) var document: ComicDocument?
    /// Full pages, and small ones for the thumbnail strip.
    @ObservationIgnored private(set) var pageCache: ComicPageCache?
    @ObservationIgnored private(set) var thumbnailCache: ComicPageCache?
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let sessions: SessionLog
    @ObservationIgnored private let syncer: ProgressSyncer?
    @ObservationIgnored private let api: AuroraAPI?
    @ObservationIgnored private var reading: ReadingSession?
    @ObservationIgnored private var pace: PaceTracker
    @ObservationIgnored private var landingJump = false
    /// The page that is saved and shared. `page` is what's on screen, which can be a peek.
    @ObservationIgnored private var readingPage: Int
    @ObservationIgnored private var browsing = BrowsingGuard()
    @ObservationIgnored private let placeSender = PlaceSender()
    private static let paceKey = "comicReader.secondsPerPage"
    @ObservationIgnored private var lastActivity = Date()
    private static let sessionIdleGap: TimeInterval = 10 * 60

    init(book: LocalBook, library: LibraryStore, sessions: SessionLog, api: AuroraAPI?) {
        bookId = book.id
        title = book.title
        page = book.comic?.page ?? 0
        readingPage = book.comic?.page ?? 0
        pageCount = book.comic?.pageCount ?? 0
        rightToLeft = book.comic?.rightToLeft ?? false
        vertical = book.comic?.vertical ?? false
        bookmarks = book.comic?.bookmarks ?? []
        self.library = library
        self.sessions = sessions
        self.api = api
        syncer = api.map { ProgressSyncer(api: $0, library: library, bookId: book.id) }
        browsing = .comic(pageCount: book.comic?.pageCount ?? 0)
        let saved = UserDefaults.standard.double(forKey: Self.paceKey)
        var pace = PaceTracker(secondsPerPosition: saved > 0 ? saved : nil)
        // A comic page can take a few seconds; quicker than that is flipping.
        pace.minSecondsPerPosition = 2
        self.pace = pace
    }

    var percent: Double { ComicLayout.percent(page: page, pageCount: pageCount) }
    var isLinked: Bool { library.book(id: bookId)?.isLinked ?? false }
    var showsTwoUp: Bool {
        // Panel by panel is one page at a time.
        if preferences.panelView { return false }
        return switch preferences.spreadMode {
        case .single: false
        case .double: true
        case .auto: ComicLayout.prefersTwoUp(viewSize: viewSize)
        }
    }

    /// The later page of what's showing: where the slider and thumbnails point.
    var shownPage: Int {
        guard !vertical, !spreads.isEmpty else { return page }
        return spreads[ComicLayout.spreadIndex(of: page, in: spreads)].last ?? page
    }

    /// "Page 12 of 24", or "Pages 12–13 of 24" with two showing.
    var pageText: String {
        guard pageCount > 0 else { return "" }
        let spread = vertical || spreads.isEmpty ? [page] : spreads[ComicLayout.spreadIndex(of: page, in: spreads)]
        if spread.count == 2 { return "Pages \(spread[0] + 1)–\(spread[1] + 1) of \(pageCount)" }
        return "Page \(page + 1) of \(pageCount)"
    }

    /// The slider and thumbnails run right to left only when pages turn that way.
    var stripRightToLeft: Bool { rightToLeft && !vertical }

    /// Whether `candidate` is on screen now (for the thumbnail strip's outline).
    func isShowing(_ candidate: Int) -> Bool {
        guard !vertical, !spreads.isEmpty else { return candidate == page }
        return spreads[ComicLayout.spreadIndex(of: page, in: spreads)].contains(candidate)
    }

    func load() async {
        guard case .loading = loadState, var book = library.book(id: bookId) else { return }
        // The page read last on another device, asked for while the file opens.
        let place = PlaceSync.shared.ask(book)
        do {
            let document = try await ComicOpener.open(book, in: library)
            // A clubmate's comic was never imported here: what its file says of itself is new.
            if document.isRemote, book.lastOpenedAt == nil {
                rightToLeft = document.info?.isRightToLeft ?? false
                let rtl = rightToLeft
                library.update(bookId) {
                    $0.comic?.format = document.format == .pdf ? "pdf" : "zip"
                    $0.comic?.rightToLeft = rtl
                }
            }
            let isPlaceKnown = await place.answersInTime()
            book = library.book(id: bookId) ?? book
            let unopened = book
            self.document = document
            // Long strips open in vertical scroll unless the reader has chosen otherwise.
            if book.comic?.vertical == nil {
                vertical = await Task.detached(priority: .userInitiated) { document.looksLikeWebtoon() }.value
            }
            pageCache = ComicPageCache(document: document)
            thumbnailCache = ComicPageCache(document: document, countLimit: 300)
            pageCount = document.pageCount
            let opening = PlaceRules.opening(of: book)
            page = min(max(0, startPage(book, opening: opening)), document.pageCount - 1)
            let start = page
            readingPage = start
            browsing = .comic(pageCount: pageCount)
            library.update(bookId) {
                $0.lastOpenedAt = Date()
                $0.comic?.pageCount = document.pageCount
                $0.opened(at: opening)
                // This device's place from now on, even if the reader closes the comic right away.
                switch opening {
                case .saved: break
                case .shelf(let percent):
                    $0.comic?.page = start
                    $0.percent = percent
                case .other(let place):
                    $0.comic?.page = start
                    $0.percent = place.percent
                }
            }
            relayout()
            nextUp = ComicRun.next(after: book, in: library.books)
            loadState = .ready(document)
            updateTimeLeft()
            UIApplication.shared.isIdleTimerDisabled = preferences.keepAwake
            if !isPlaceKnown {
                Task { if let late = await place.place() { offer(late, unopened: unopened) } }
            }
            // Find the wide (two-page) spreads without holding up the first page. In one read from
            // its owner's iCloud, only those it names itself: looking would fetch them all.
            if document.isRemote {
                widePages = document.info?.doublePages ?? []
                return relayout()
            }
            Task {
                let wide = await Task.detached(priority: .utility) { document.widePages() }.value
                widePages = wide
                relayout()
            }
        } catch {
            loadState = .failed(ErrorText.reason(error))
        }
    }

    /// Opens at the saved page, at the page read later on another device (with the way back to
    /// this one), or at progress logged another way when it's ahead or was set back by hand.
    private func startPage(_ book: LocalBook, opening: PlaceRules.Opening) -> Int {
        let saved = book.comic?.page ?? 0
        switch opening {
        case .saved:
            return saved
        case .shelf(let target):
            guard let count = book.comic?.pageCount, count > 0 else { return saved }
            return ComicLayout.page(atPercent: target, pageCount: count)
        case .other(let place):
            guard let page = place.page else { return saved }
            if PlaceRules.offersWayBack(from: book, to: place) {
                jumpBack.willJump(from: spot(saved))
            }
            return page
        }
    }

    func setViewSize(_ size: CGSize) {
        guard size != viewSize, size.width > 0, size.height > 0 else { return }
        let before = showsTwoUp
        viewSize = size
        if before != showsTwoUp || spreads.isEmpty { relayout() }
    }

    private func relayout() {
        guard pageCount > 0 else { return }
        let next = ComicLayout.spreads(
            pageCount: pageCount,
            twoUp: showsTwoUp,
            coverAlone: preferences.coverAlone,
            widePages: widePages
        )
        if next != spreads { spreads = next }
    }

    // MARK: - Moving

    @ObservationIgnored weak var controller: ComicPageJumping?

    /// From the thumbnails or the slider. A jump further than the next page offers
    /// "Back to page N" afterwards.
    func jump(toPage target: Int) {
        guard pageCount > 0 else { return }
        let target = min(max(0, target), pageCount - 1)
        if !isShowing(target), abs(target - shownPage) > 1 {
            jumpBack.willJump(from: spot(shownPage))
        }
        land(on: target)
    }

    /// A page the pills can go back to: "page 12".
    private func spot(_ page: Int) -> JumpBack<Int>.Place { .init(position: page, label: "page \(page + 1)") }

    // MARK: - Bookmarks

    /// A page on screen is bookmarked.
    var isBookmarked: Bool { bookmarks.contains { isShowing($0) } }

    /// Marks the page showing (the later one of two), or unmarks what's showing.
    func toggleBookmark() {
        if isBookmarked {
            bookmarks.removeAll { isShowing($0) }
        } else {
            bookmarks.append(shownPage)
            bookmarks.sort()
        }
        saveBookmarks()
    }

    func removeBookmark(_ page: Int) {
        bookmarks.removeAll { $0 == page }
        saveBookmarks()
    }

    private func saveBookmarks() {
        let marks = bookmarks
        library.update(bookId) { $0.comic?.bookmarks = marks.isEmpty ? nil : marks }
    }

    // MARK: - Going back, and moving the place

    /// Goes back to where the reader jumped from, and offers the jump's target instead.
    func goBack() {
        guard let back = jumpBack.place else { return }
        jumpBack.willJump(from: spot(shownPage))
        land(on: back.position)
    }

    func dismissJumpBack() { jumpBack.clear() }

    /// Makes the page on screen the reader's place, even when it's behind where they were, as
    /// in the book reader: saved here, and sent to their shelf, spoiler gate and clubs.
    func setPlaceHere() {
        guard pageCount > 0 else { return }
        let old = readingPage
        makePlace(page)
        // One tap moves the place, so a stray one needs a way back.
        placeUndo.placeMoved(from: spot(old), percent: ComicLayout.percent(page: old, pageCount: pageCount), to: percent)
    }

    /// Takes back "Set my place here": the old page is the reader's place again, here and on
    /// their shelf, and the comic turns to it.
    func undoSetPlace() {
        guard let old = placeUndo.place else { return }
        placeUndo.clear()
        land(on: old.position)
        makePlace(old.position)
    }

    func dismissPlaceUndo() { placeUndo.clear() }

    private func makePlace(_ place: Int) {
        page = place
        browsing = .comic(pageCount: pageCount)
        jumpBack.clear()
        updateTimeLeft()
        savePlace(at: Date())
        placeSender.send("page \(place + 1)", with: syncer)
    }

    /// The page on screen is the reader's place from now on.
    private func savePlace(at now: Date) {
        let place = page
        let percent = percent
        readingPage = place
        library.update(bookId) {
            $0.comic?.page = place
            $0.percent = percent
            $0.chapter = nil
            $0.placeMoved(now: now)
        }
        PlaceSync.shared.changed()
    }

    /// Offers the page read on another device, over the page the comic opened on.
    func offer(_ place: ReadingPlace, unopened: LocalBook) {
        guard let page = place.page, PlaceRules.offersLate(place, for: unopened) else { return }
        placeOffer.willJump(from: .init(position: place, label: "page \(page + 1)"))
    }

    /// Turns to the page read on another device, as in the book reader.
    func takePlaceOffer() {
        guard let place = placeOffer.place?.position, let page = place.page else { return }
        placeOffer.clear()
        library.update(bookId) {
            $0.comic?.page = page
            $0.went(to: place)
        }
        PlaceSync.shared.changed()
        // First, or the jump would count as a peek away from the old page.
        readingPage = page
        jump(toPage: page)
    }

    func dismissPlaceOffer() { placeOffer.clear() }

    private func land(on target: Int) {
        landingJump = true
        controller?.jump(toPage: target)
        landingJump = false
    }

    /// The page controller settled on a spread.
    func showing(spread index: Int) {
        guard spreads.indices.contains(index), let last = spreads[index].last else { return }
        showing(page: last)
    }

    /// The vertical strip scrolled onto a page (or the pager settled on one).
    func showing(page shown: Int) {
        guard shown != page, shown >= 0, shown < max(1, pageCount) else { return }
        page = shown
        let now = Date()
        if !isBookClosed { touchSession(at: now) }
        // A peek elsewhere in the comic isn't saved or synced until the reader settles in
        // there, as in the book reader; closing the comic returns them to their place.
        let isReading = browsing.record(
            percent: percent,
            readingPercent: ComicLayout.percent(page: readingPage, pageCount: pageCount),
            isJump: landingJump
        )
        if !landingJump {
            jumpBack.didTurnPage()
            placeUndo.didTurnPage()
            if isReading {
                pace.record(position: shown, at: now)
                if let spp = pace.secondsPerPosition { UserDefaults.standard.set(spp, forKey: Self.paceKey) }
            }
            placeOffer.didTurnPage()
        }
        updateTimeLeft()
        guard isReading else { return }
        savePlace(at: now)
        syncer?.positionChanged()
    }

    private func updateTimeLeft() {
        timeLeft = pace.timeLeft(positions: max(0, pageCount - 1 - shownPage))
    }

    /// "8 min left in this issue", once the reader's pace is known.
    var timeLeftText: String? {
        guard let timeLeft, timeLeft > 0 else { return nil }
        return "\(PaceTracker.describe(timeLeft)) left in this issue"
    }

    /// What the card after the last page shows for the next issue.
    func nextUpCard(open: @escaping (LocalBook) -> Void) -> ComicNextUp? {
        guard let next = nextUp else { return nil }
        let detail: String
        if next.percent > 0.5, !ComicRun.isFinished(next) {
            detail = "Continue at \(Percent.whole(next.percent))%"
        } else if let pages = next.comic?.pageCount, pages > 0 {
            detail = "\(pages) pages"
        } else {
            detail = next.isAway ? (next.home?.kind ?? .iCloud).within : "On this \(DeviceName.casual)"
        }
        return ComicNextUp(title: next.title, detail: detail, cover: library.coverImage(for: next)) { open(next) }
    }

    func setVertical(_ on: Bool) {
        guard on != vertical else { return }
        vertical = on
        library.update(bookId) { $0.comic?.vertical = on }
    }

    func toggleDirection() {
        rightToLeft.toggle()
        let rtl = rightToLeft
        library.update(bookId) { $0.comic?.rightToLeft = rtl }
    }

    // MARK: - Lifecycle

    /// Saves the place and ends the sitting, which it returns (for the closed cover).
    @discardableResult
    func flush() -> ReadingSession? {
        syncer?.positionChanged(force: true)
        PlaceSync.shared.closing()
        let sitting = endSession()
        endPresence()
        UIApplication.shared.isIdleTimerDisabled = false
        return sitting
    }

    func resume() {
        if case .ready = loadState { UIApplication.shared.isIdleTimerDisabled = preferences.keepAwake }
        pingPresence()
    }

    private var presenceBookId: UUID? { library.book(id: bookId)?.auroraBookId }

    /// "Reading now" for friends while the comic is open, as in the book reader.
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

    private func touchSession(at now: Date) {
        if let current = reading, now.timeIntervalSince(lastActivity) > Self.sessionIdleGap {
            sessions.upsert(current)
            reading = nil
        }
        lastActivity = now
        if var current = reading {
            current.endedAt = now
            current.endPercent = percent
            reading = current
        } else {
            reading = ReadingSession(id: UUID(), bookId: bookId, startedAt: now, endedAt: now, startPercent: percent, endPercent: percent)
        }
    }

    @discardableResult
    private func endSession() -> ReadingSession? {
        guard var current = reading else { return nil }
        let tail = min(Date().timeIntervalSince(lastActivity), 5 * 60)
        current.endedAt = lastActivity.addingTimeInterval(tail)
        current.endPercent = percent
        sessions.upsert(current)
        reading = nil
        return current
    }

    // MARK: - Book mode

    var author: String? { library.book(id: bookId)?.authors.first }
    var shelfEntryId: UUID? { file?.shelfEntryId }
    var file: LocalBook? { library.book(id: bookId) }
    var coverImage: UIImage? { library.book(id: bookId).flatMap { library.coverImage(for: $0) } }

    /// The first page at full screen size, for the closed cover.
    func fullCoverImage() async -> UIImage? {
        guard let cache = pageCache, pageCount > 0 else { return nil }
        return await withCheckedContinuation { continuation in
            cache.image(page: 0, maxPixels: 2400, crop: false) { continuation.resume(returning: $0) }
        }
    }
}

extension ComicReaderModel: OpenPages {
    var chapter: String? { nil }
    var isReady: Bool { if case .ready = loadState { true } else { false } }
    var coverPage: Int? { shownPage }
    var coverPageCount: Int? { pageCount }
    var closesOnFold: Bool { preferences.bookMode }
    var jumpBackTitle: String? { jumpBack.title }
    var placeUndoTitle: String? { placeUndo.undoTitle }
    var placeOfferTitle: String? { placeOffer.offerTitle }
    func goToPlaceOffer() { takePlaceOffer() }
    func leavePage() { flush() }
    func leaveCover() { flush() }
}
