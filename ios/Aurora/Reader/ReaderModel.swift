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
    /// "Page 12 of 40 in chapter", plus the book page once it can be estimated.
    private(set) var pageLabel: String?
    /// Time left in the current chapter and in the whole book, at the reader's pace.
    private(set) var chapterTimeLeft: TimeInterval?
    private(set) var bookTimeLeft: TimeInterval?
    /// Pages left in the current chapter.
    private(set) var chapterPagesLeft: Int?
    /// Where the book opens: the saved position, or the synced percent for a new device.
    private(set) var initialPosition: Position?

    var preferences = ReaderPreferences.load() {
        didSet {
            guard preferences != oldValue else { return }
            preferences.save()
            applyStyle()
            UIApplication.shared.isIdleTimerDisabled = preferences.keepAwake
        }
    }

    private(set) var systemIsDark = false
    var textStyle: TextStyle { preferences.textStyle() }
    var theme: ReaderTheme { preferences.theme(systemIsDark: systemIsDark) }

    @ObservationIgnored weak var controller: PagedReaderController?
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let sessions: SessionLog
    @ObservationIgnored private let syncer: ProgressSyncer?
    @ObservationIgnored private var session: BookSession?
    @ObservationIgnored private var lastPosition: Position?
    @ObservationIgnored private var lastInfo: PageInfo?
    @ObservationIgnored private var pace: PaceTracker
    @ObservationIgnored private var browsing = BrowsingGuard()
    @ObservationIgnored private var reading: ReadingSession?
    @ObservationIgnored private var lastActivity = Date()

    private static let paceKey = "reader.secondsPerPosition"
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
        let saved = UserDefaults.standard.double(forKey: Self.paceKey)
        pace = PaceTracker(secondsPerPosition: saved > 0 ? saved : nil)
    }

    var isLinked: Bool { library.book(id: bookId)?.isLinked ?? false }

    func load() async {
        guard case .loading = loadState, let book = library.book(id: bookId) else { return }
        do {
            let document = try await BookOpener.open(library.fileURL(for: book))
            let session = BookSession(document: document)
            self.session = session
            library.update(bookId) {
                $0.lastOpenedAt = Date()
                if $0.bookKey == nil { $0.bookKey = document.bookKey }
            }
            tableOfContents = ReaderTOCItem.flatten(document.tableOfContents, in: document)
            initialPosition = await resolveInitialPosition(book: book, session: session)
            loadState = .ready(session)
            UIApplication.shared.isIdleTimerDisabled = preferences.keepAwake
            // Measure every chapter (for percentages) without holding up the first page.
            Task {
                await session.prepare()
                refreshProgress()
            }
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    /// Saved ReaderKit position → migrated Readium locator → the furthest synced or local
    /// percent → the start of the book.
    private func resolveInitialPosition(book: LocalBook, session: BookSession) async -> Position {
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
        if percent > 0 {
            await session.prepare()
            if let progress = session.progress { return progress.position(atPercent: percent) }
        }
        return Position(index: 0, offset: 0, href: document.readingOrder.first?.href)
    }

    func positionChanged(_ position: Position, info: PageInfo) {
        let now = Date()
        lastPosition = position
        lastInfo = info
        if let progress = session?.progress { percent = progress.percent(at: position) }
        chapter = chapterTitle(for: position) ?? chapter
        updatePages(info)
        touchSession(at: now)

        // A peek elsewhere in the book (contents, a link) isn't saved or synced until the
        // reader settles in there; closing the book returns them to their place.
        let readingPercent = library.book(id: bookId)?.percent ?? percent
        guard browsing.record(percent: percent, readingPercent: readingPercent, isJump: info.isJump) else { return }
        let json = PositionCodec.encode(position)
        let percent = percent
        let chapter = chapter
        library.update(bookId) {
            $0.lastLocatorJSON = json
            $0.percent = percent
            $0.chapter = chapter
        }
        pace.record(position: info.bookPage ?? info.pageInChapter, at: now)
        if let spp = pace.secondsPerPosition { UserDefaults.standard.set(spp, forKey: Self.paceKey) }
        syncer?.positionChanged()
    }

    /// Once every chapter is measured, percentages become exact.
    private func refreshProgress() {
        guard let position = lastPosition, let progress = session?.progress else { return }
        percent = progress.percent(at: position)
        guard !browsing.isBrowsing else { return }
        let percent = percent
        library.update(bookId) { $0.percent = percent }
    }

    /// Sends any unsynced position and closes the sitting (on close or backgrounding).
    func flush() {
        syncer?.positionChanged(force: true)
        endSession()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Resumes keep-awake when the app comes back to the foreground.
    func resume() {
        if case .ready = loadState { UIApplication.shared.isIdleTimerDisabled = preferences.keepAwake }
    }

    func go(to item: ReaderTOCItem) {
        guard let session else { return }
        Task {
            if let position = await session.position(forLink: item.link) {
                controller?.go(to: position, animated: false)
            }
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
        return best ?? session.cachedContent(at: position.index)?.title
    }

    private func updatePages(_ info: PageInfo) {
        let lastShown = info.pageInChapter + info.visiblePages - 1
        let chapterLeft = max(0, info.chapterPageCount - 1 - lastShown)
        chapterPagesLeft = chapterLeft
        chapterTimeLeft = pace.timeLeft(positions: chapterLeft)
        var label = info.visiblePages > 1 && lastShown > info.pageInChapter
            ? "Pages \(info.pageInChapter + 1)–\(lastShown + 1) of \(info.chapterPageCount) in chapter"
            : "Page \(info.pageInChapter + 1) of \(info.chapterPageCount) in chapter"
        if let page = info.bookPage, let count = info.bookPageCount {
            bookTimeLeft = pace.timeLeft(positions: max(0, count - 1 - page))
            label += " · about \(page + 1) of \(count)"
        } else {
            bookTimeLeft = nil
        }
        pageLabel = label
    }

    // MARK: - Sessions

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

    private func endSession() {
        guard var current = reading else { return }
        // Count the time since the last page turn too, capped so a forgotten tab doesn't inflate it.
        let tail = min(Date().timeIntervalSince(lastActivity), 5 * 60)
        current.endedAt = lastActivity.addingTimeInterval(tail)
        current.endPercent = percent
        sessions.upsert(current)
        reading = nil
    }
}

/// A flattened table-of-contents row with its nesting depth.
struct ReaderTOCItem: Identifiable {
    let id = UUID()
    let title: String
    let depth: Int
    /// Package path with an optional `#fragment`, resolved to a position when tapped.
    let link: String
    /// Reading-order index of the entry's file, when it's in the spine.
    let chapterIndex: Int?
    let fragment: String?

    static func flatten(_ entries: [TOCEntry], in document: EPUBDocument, depth: Int = 0) -> [ReaderTOCItem] {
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
