import Foundation
import Observation
import ReadiumNavigator
import ReadiumShared
import UIKit

/// State for one open book: the publication, where the reader is, how fast they're
/// going, and the navigator that renders it.
@MainActor
@Observable
final class ReaderModel {
    enum LoadState {
        case loading
        case ready(Publication)
        case failed(String)
    }

    let bookId: UUID
    private(set) var loadState: LoadState = .loading
    private(set) var title: String
    private(set) var chapter: String?
    private(set) var percent: Double
    private(set) var tableOfContents: [ReaderTOCItem] = []
    /// Time left in the current section and in the whole book, at the reader's pace.
    private(set) var chapterTimeLeft: TimeInterval?
    private(set) var bookTimeLeft: TimeInterval?
    /// Pages (positions) left in the current section.
    private(set) var chapterPagesLeft: Int?

    var preferences = ReaderPreferences.load() {
        didSet {
            guard preferences != oldValue else { return }
            preferences.save()
            applyPreferences()
            UIApplication.shared.isIdleTimerDisabled = preferences.keepAwake
        }
    }

    @ObservationIgnored weak var navigator: EPUBNavigatorViewController?
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let sessions: SessionLog
    @ObservationIgnored private let syncer: ProgressSyncer?
    @ObservationIgnored private var systemIsDark = false
    @ObservationIgnored private var positionsByResource: [[Locator]] = []
    @ObservationIgnored private var totalPositions = 0
    @ObservationIgnored private var pace: PaceTracker
    @ObservationIgnored private var session: ReadingSession?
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

    var initialLocation: Locator? {
        guard let json = library.book(id: bookId)?.lastLocatorJSON,
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let value = JSONValue(object)
        else { return nil }
        return try? Locator(json: value)
    }

    var isLinked: Bool { library.book(id: bookId)?.isLinked ?? false }

    var epubPreferences: EPUBPreferences {
        preferences.epubPreferences(systemIsDark: systemIsDark)
    }

    func load() async {
        guard case .loading = loadState, let book = library.book(id: bookId) else { return }
        do {
            let publication = try await PublicationService.shared.open(fileAt: library.fileURL(for: book))
            library.update(bookId) { $0.lastOpenedAt = Date() }
            loadState = .ready(publication)
            UIApplication.shared.isIdleTimerDisabled = preferences.keepAwake
            if case .success(let links) = await publication.tableOfContents() {
                tableOfContents = ReaderTOCItem.flatten(links)
            }
            if case .success(let positions) = await publication.positionsByReadingOrder() {
                positionsByResource = positions
                totalPositions = positions.reduce(0) { $0 + $1.count }
            }
            updateTimeLeft(for: initialLocation)
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    func locationChanged(_ locator: Locator) {
        let now = Date()
        if let value = ProgressPolicy.percent(fromTotalProgression: locator.locations.totalProgression) {
            percent = value
        }
        chapter = locator.title ?? chapter
        let json = try? locator.jsonString()
        let percent = percent
        let chapter = chapter
        library.update(bookId) {
            $0.lastLocatorJSON = json ?? $0.lastLocatorJSON
            $0.percent = percent
            $0.chapter = chapter
        }

        if let position = locator.locations.position {
            pace.record(position: position, at: now)
            if let spp = pace.secondsPerPosition { UserDefaults.standard.set(spp, forKey: Self.paceKey) }
        }
        updateTimeLeft(for: locator)
        touchSession(at: now)
        syncer?.positionChanged()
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
        Task { _ = await navigator?.go(to: item.link) }
    }

    func setSystemAppearance(isDark: Bool) {
        systemIsDark = isDark
        applyPreferences()
    }

    // MARK: - Time left

    private func updateTimeLeft(for locator: Locator?) {
        guard totalPositions > 0, let locator, let position = locator.locations.position else {
            chapterTimeLeft = nil
            bookTimeLeft = nil
            chapterPagesLeft = nil
            return
        }
        bookTimeLeft = pace.timeLeft(positions: max(0, totalPositions - position))
        if let resource = positionsByResource.first(where: { $0.first?.href.string == locator.href.string }),
           let last = resource.last?.locations.position
        {
            let left = max(0, last - position)
            chapterPagesLeft = left
            chapterTimeLeft = pace.timeLeft(positions: left)
        } else {
            chapterPagesLeft = nil
            chapterTimeLeft = nil
        }
    }

    // MARK: - Sessions

    private func touchSession(at now: Date) {
        if let current = session, now.timeIntervalSince(lastActivity) > Self.sessionIdleGap {
            sessions.upsert(current)
            session = nil
        }
        lastActivity = now
        if var current = session {
            current.endedAt = now
            current.endPercent = percent
            session = current
        } else {
            session = ReadingSession(id: UUID(), bookId: bookId, startedAt: now, endedAt: now, startPercent: percent, endPercent: percent)
        }
    }

    private func endSession() {
        guard var current = session else { return }
        // Count the time since the last page turn too, capped so a forgotten tab doesn't inflate it.
        let tail = min(Date().timeIntervalSince(lastActivity), 5 * 60)
        current.endedAt = lastActivity.addingTimeInterval(tail)
        current.endPercent = percent
        sessions.upsert(current)
        session = nil
    }

    private func applyPreferences() {
        navigator?.submitPreferences(epubPreferences)
    }
}

/// A flattened table-of-contents row with its nesting depth.
struct ReaderTOCItem: Identifiable {
    let id = UUID()
    let link: Link
    let title: String
    let depth: Int

    static func flatten(_ links: [Link], depth: Int = 0) -> [ReaderTOCItem] {
        links.flatMap { link -> [ReaderTOCItem] in
            let title = link.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let row = title.isEmpty ? [] : [ReaderTOCItem(link: link, title: title, depth: depth)]
            return row + flatten(link.children, depth: depth + 1)
        }
    }
}
