import Foundation

/// What the "Log Audible Screenshot" Shortcuts action did last ("Working: saved 2:31 PM", or the
/// fix). The action runs in the app's own process, so it is kept in the app's standard defaults.
/// Sharing a screenshot to Book Worms (AudibleShare) shows its result on the spot instead.
struct AudibleLogStatus: Codable, Equatable {
    enum Outcome: String, Codable {
        /// A place was saved (or was already up to date).
        case saved
        /// The shortcut ran but no picture reached the action: the Screenshot box wasn't linked,
        /// or Take Screenshot wasn't the action right before it. The most common setup mistake.
        case noScreenshot
        /// A picture came in but it wasn't Audible's player (Audible opened on its library, or
        /// the screenshot was taken before the player had loaded).
        case notPlayer
        /// The player was read but the place couldn't be saved (no book marked reading, offline,
        /// the audiobook's length unknown, two books fit).
        case notSaved
    }

    var outcome: Outcome
    var at: Date

    /// What the setup screen says about the last run, in a line.
    func summary(now: Date = Date(), calendar: Calendar = .current) -> String {
        let when = Self.when(at, now: now, calendar: calendar)
        switch outcome {
        case .saved: return "Working. Last saved \(when)."
        case .noScreenshot: return "Your shortcut ran \(when), but no screenshot reached Book Worms. See Not working? below."
        case .notPlayer: return "Your shortcut ran \(when), but the screenshot wasn't Audible's player. See Not working? below."
        case .notSaved: return "Your shortcut ran \(when) and read the player, but couldn't save your place. The notification said why."
        }
    }

    var isProblem: Bool { outcome != .saved }

    static func when(_ date: Date, now: Date, calendar: Calendar) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "today at \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday at \(time)"
        }
        return "on \(date.formatted(.dateTime.month(.abbreviated).day())) at \(time)"
    }

    // MARK: Storage

    static let key = "audibleLog.lastRun"

    static func load(from defaults: UserDefaults = .standard) -> AudibleLogStatus? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(AudibleLogStatus.self, from: data)
    }

    static func record(_ outcome: Outcome, at date: Date = Date(), in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(AudibleLogStatus(outcome: outcome, at: date)) else { return }
        defaults.set(data, forKey: key)
    }
}

/// The website's guide to sharing an Audible screenshot to Book Worms, to send to a friend
/// (bookworms.live/audible, which opens Settings → Log Audible from a screenshot in the app when
/// it's installed: /audible is a universal link).
enum AudibleGuide {
    static let path = "audible"
}
