import ActivityKit
import AppIntents
import Foundation

/// The reading timer on the Lock Screen and in the Dynamic Island (a Live Activity). The app
/// starts, updates and ends it (`ReadingTimerStore`); the widget extension draws it
/// (`ReadingTimerLiveActivity`). Its Pause and Resume buttons run `ToggleReadingTimerIntent`.
struct ReadingTimerAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When the clock would have started had it never paused, so it can count up by itself.
        var runningSince: Date
        /// The time read, frozen, while paused. Nil while running.
        var pausedElapsed: Int?

        var isPaused: Bool { pausedElapsed != nil }

        /// Seconds timed at `now`.
        func elapsed(at now: Date = Date()) -> Int {
            pausedElapsed ?? max(0, Int(now.timeIntervalSince(runningSince)))
        }

        /// The same clock, paused or started again at `now`.
        func toggled(pause: Bool, at now: Date = Date()) -> ContentState {
            if pause {
                return isPaused ? self : ContentState(runningSince: runningSince, pausedElapsed: elapsed(at: now))
            }
            guard let frozen = pausedElapsed else { return self }
            return ContentState(runningSince: now.addingTimeInterval(-TimeInterval(frozen)), pausedElapsed: nil)
        }
    }

    let title: String
    let author: String?
    let shelfEntryId: UUID
    /// The book's page, opened by tapping the Live Activity.
    let bookId: UUID?
}

/// Pause or Resume on the Live Activity. iOS runs it in the app (a `LiveActivityIntent`), which
/// changes the timer on the account; the Live Activity moves at once either way.
struct ToggleReadingTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause or resume the reading timer"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Pause")
    var pause: Bool

    init() {}

    init(pause: Bool) {
        self.pause = pause
    }

    func perform() async throws -> some IntentResult {
        await ReadingTimerControl.setPaused(pause)
        return .result()
    }
}

/// What the Live Activity's buttons do. In the app, `handler` (set by `ReadingTimerStore`) does
/// it all; without it, the activity moves here and the account is told over REST with the
/// token the app shares with its widgets.
enum ReadingTimerControl {
    /// Set by the app: pauses or resumes through the app's own store.
    @MainActor static var handler: ((Bool) async -> Void)?

    static func setPaused(_ pause: Bool) async {
        if let handler = await MainActor.run(body: { handler }) {
            await handler(pause)
            return
        }
        for activity in Activity<ReadingTimerAttributes>.activities {
            let state = activity.content.state.toggled(pause: pause)
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
        var auth = WidgetStore.readAuth()
        if let fresh = WidgetActions.freshAuth { auth = await fresh() ?? auth }
        guard let auth, auth.isValid() else { return }
        var request = URLRequest(url: auth.url.appending(path: "rest/v1/rpc/\(pause ? "pause_reading_timer" : "resume_reading_timer")"))
        request.httpMethod = "POST"
        request.setValue(auth.key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(auth.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        _ = try? await WidgetServer.session.data(for: request)
    }
}
