import Foundation

/// The reading timer: time a sitting with any book (paper, Kindle, Audible), then log where you
/// got to with the minutes attached. One timer per reader, kept on the account
/// (`reading_timers`), so it runs on the website and the iPhone at once. Mirrors
/// src/domain/reading-timer.ts (a test there keeps the words and limits in step).
struct ReadingTimer: Codable, Equatable {
    let userBookId: UUID
    let startedAt: Date
    /// Set while paused.
    var pausedAt: Date?
    /// Seconds spent paused before the current run.
    var pausedSeconds: Int

    enum CodingKeys: String, CodingKey {
        case userBookId = "user_book_id"
        case startedAt = "started_at"
        case pausedAt = "paused_at"
        case pausedSeconds = "paused_seconds"
    }

    /// A log holds at most a day of minutes (the database checks the same).
    static let maxMinutes = 1440

    var isPaused: Bool { pausedAt != nil }

    /// Seconds timed so far: from the start to now (or to the pause), less the time paused.
    func elapsedSeconds(at now: Date = Date()) -> Int {
        let end = pausedAt ?? now
        return max(0, Int(end.timeIntervalSince(startedAt).rounded(.down)) - pausedSeconds)
    }

    /// When the clock would have started had it never paused, for a clock that counts up.
    var runningSince: Date { startedAt.addingTimeInterval(TimeInterval(pausedSeconds)) }

    /// The minutes a sitting adds to its log: rounded to the nearest minute, at most a day.
    /// Under half a minute is no time at all, so a timer started by mistake adds nothing.
    static func minutes(elapsedSeconds: Int) -> Int? {
        let minutes = Int((Double(elapsedSeconds) / 60).rounded())
        return minutes >= 1 ? min(maxMinutes, minutes) : nil
    }

    /// Longer than this in one sitting and the timer was probably left running (overnight, say),
    /// so the log form asks for the time read instead of filling it in.
    static let longMinutes = 240

    /// What the log form fills in for a timed sitting, and what it says about it. A timer that
    /// ran past `longMinutes` leaves the field empty, so a forgotten one never adds hours
    /// nobody read.
    static func logFill(timedMinutes: Int?) -> (minutes: Int?, note: String) {
        guard let timed = timedMinutes, timed > longMinutes else {
            return (timedMinutes, "Saving ends the timer. Change the time if you stepped away.")
        }
        let ran = timed >= maxMinutes ? "a day or more" : minutesText(timed)
        return (nil, "Your timer ran for \(ran), so it may have been left on. Enter the minutes you read, or leave it empty. Saving ends the timer.")
    }

    /// "4:07", "12:30", "1:02:03".
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// "25 min", "1 hr", "1 hr 5 min".
    static func minutesText(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return "\(m) min" }
        let rest = m % 60
        return rest == 0 ? "\(m / 60) hr" : "\(m / 60) hr \(rest) min"
    }

    /// The same words as the website's timer bar.
    enum Words {
        static let start = "Start timer"
        static let pause = "Pause"
        static let resume = "Resume"
        static let stop = "Stop and log"
        static let discard = "Discard"
        static let paused = "Paused"
        static let timeRead = "Time read"
    }
}
