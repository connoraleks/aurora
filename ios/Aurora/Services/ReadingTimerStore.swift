import ActivityKit
import Foundation
import Observation

/// The reading timer in the app: the bar above the tabs (`ReadingTimerBar`), "Start timer" on a
/// book's page, and the Live Activity on the Lock Screen. The account holds the timer, so one
/// started on the website shows here too (read again whenever the app comes back).
///
/// Changes show at once and are saved behind; a failed save reloads what the account has.
@MainActor
@Observable
final class ReadingTimerStore {
    static let shared = ReadingTimerStore()

    private(set) var timer: ReadingTimer?
    /// The book being timed, for the bar and the Lock Screen.
    private(set) var title = ""
    private(set) var bookId: UUID?
    private(set) var author: String?
    /// The last thing that went wrong, for the bar to say.
    var error: String?
    /// Set by Stop: the log sheet to open, with the time read filled in.
    var logging: Logging?

    struct Logging: Identifiable, Equatable {
        let id = UUID()
        let shelfEntryId: UUID
        let minutes: Int?
    }

    @ObservationIgnored private var api: AuroraAPI?
    @ObservationIgnored private let loads = SoloLoad()
    @ObservationIgnored private var lastLoaded: Date?

    /// Connects the store to the signed-in account and reads the timer.
    func attach(api: AuroraAPI) async {
        self.api = api
        ReadingTimerControl.handler = { pause in await ReadingTimerStore.shared.setPaused(pause) }
        await refresh()
    }

    /// Reads the timer from the account (it may have been started, paused or stopped on the website).
    func refresh() async { await loads.run { await self.fetch() } }

    /// As the app opens or comes to the front.
    func refreshIfStale() async { await loads.runIfStale(since: { lastLoaded }) { await self.fetch() } }

    private func fetch() async {
        guard let api else { return }
        do {
            if let found = try await api.readingTimer() {
                timer = found.timer
                bookId = found.bookId
                title = found.title
                author = found.author
            } else {
                timer = nil
            }
            lastLoaded = .now
            syncActivity()
        } catch {
            // Offline, or the table isn't deployed yet: keep what's showing.
        }
    }

    /// Starts timing a book (replacing a timer that's running).
    func start(_ entry: ShelfEntry) async {
        guard let api else { return }
        error = nil
        timer = ReadingTimer(userBookId: entry.id, startedAt: Date(), pausedAt: nil, pausedSeconds: 0)
        title = entry.book.title
        bookId = entry.bookId
        author = entry.book.authors.first
        syncActivity()
        do {
            try await api.startReadingTimer(shelfEntryId: entry.id)
            await refresh()
        } catch {
            self.error = "Couldn't start the timer. Check your connection."
            await refresh()
        }
    }

    func setPaused(_ paused: Bool) async {
        guard let api, var current = timer, current.isPaused != paused else { return }
        error = nil
        let now = Date()
        if paused {
            current.pausedAt = now
        } else if let pausedAt = current.pausedAt {
            current.pausedSeconds += max(0, Int(now.timeIntervalSince(pausedAt)))
            current.pausedAt = nil
        }
        timer = current
        syncActivity()
        do {
            try await api.setReadingTimerPaused(paused)
            await refresh()
        } catch {
            self.error = paused ? "Couldn't pause the timer." : "Couldn't start the timer again."
            await refresh()
        }
    }

    /// Stop: pauses the clock and opens the log form with the time read.
    func stopAndLog() async {
        guard let current = timer else { return }
        let minutes = ReadingTimer.minutes(elapsedSeconds: current.elapsedSeconds())
        logging = Logging(shelfEntryId: current.userBookId, minutes: minutes)
        if !current.isPaused { await setPaused(true) }
    }

    /// Throws the timer away (after its time went into a log, or by choice).
    func discard() async {
        guard let api, timer != nil else { return }
        timer = nil
        syncActivity()
        do {
            try await api.discardReadingTimer()
        } catch {
            self.error = "Couldn't discard the timer."
            await refresh()
        }
    }

    /// Signed out: nothing to time.
    func reset() {
        timer = nil
        api = nil
        lastLoaded = nil
        syncActivity()
    }

    // MARK: - Live Activity

    private func syncActivity() {
        let running = Activity<ReadingTimerAttributes>.activities
        guard let timer else {
            for activity in running { Task { await activity.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        let state = ReadingTimerAttributes.ContentState(
            runningSince: timer.runningSince,
            pausedElapsed: timer.isPaused ? timer.elapsedSeconds() : nil
        )
        let content = ActivityContent(state: state, staleDate: nil)
        if let current = running.first(where: { $0.attributes.shelfEntryId == timer.userBookId && $0.attributes.title == title }) {
            Task { await current.update(content) }
            for other in running where other.id != current.id { Task { await other.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        for other in running { Task { await other.end(nil, dismissalPolicy: .immediate) } }
        guard ActivityAuthorizationInfo().areActivitiesEnabled, !title.isEmpty else { return }
        let attributes = ReadingTimerAttributes(title: title, author: author, shelfEntryId: timer.userBookId, bookId: bookId)
        _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
    }
}
