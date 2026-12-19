import Foundation

/// Fixing a missed streak day: a reader who read but forgot to log marks a day from the past
/// week as read. A fixed day keeps a streak going and counts for nothing else (no pages, no
/// reading days, rings, league or duels). Mirrors src/domain/streak-fix.ts; the limits match
/// public.fix_streak_day in the database.
enum StreakFix {
    /// How many days back a day can be fixed (yesterday is 1).
    static let daysBack = 7
    /// How many fixed days any 30 days may hold.
    static let perThirtyDays = 4

    enum State: String, Codable {
        case read, fixed, missed
    }

    struct Day: Codable, Hashable, Identifiable {
        /// YYYY-MM-DD in the reader's time zone.
        let date: String
        let state: State
        var id: String { date }
    }

    /// What `GET /api/v1/stats` sends as `streakFix`: the past week, oldest first, and how
    /// many fixes are left.
    struct Week: Codable, Hashable {
        let days: [Day]
        let left: Int
    }

    /// Worth showing: a day of the past week is missed or fixed, and the reader has read before.
    static func shows(_ week: Week?, hasActivity: Bool) -> Bool {
        guard let week, hasActivity else { return false }
        return week.days.contains { $0.state != .read }
    }

    /// The line under the week: what a fix does and how many are left.
    static func note(left: Int) -> String {
        let count = left == 0 ? "No fixes left for now" : "\(left) \(left == 1 ? "fix" : "fixes") left"
        return "Read but forgot to log? Mark the day and your streak keeps going. It adds no pages. \(count) (up to \(perThirtyDays) in any 30 days)."
    }

    /// What the server's refusal means, in words.
    static func errorText(_ message: String) -> String {
        if message.contains("no_fixes_left") { return "You can fix up to \(perThirtyDays) days in any 30." }
        if message.contains("too_old") { return "You can fix a day from the past week." }
        if message.contains("not_past") { return "Pick a day before today." }
        return "Couldn't fix that day. Try again."
    }

    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    private static func parts(_ date: String) -> (weekday: Int, month: Int, day: Int)? {
        guard let d = DateFormatting.day.date(from: String(date.prefix(10))) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.weekday, .month, .day], from: d)
        guard let w = c.weekday, let m = c.month, let day = c.day else { return nil }
        return (w - 1, m - 1, day)
    }

    /// "Mon 14": a day's chip.
    static func short(_ date: String) -> String {
        guard let p = parts(date) else { return date }
        return "\(weekdays[p.weekday].prefix(3)) \(p.day)"
    }

    /// "Monday, December 14": the same day for VoiceOver.
    static func long(_ date: String) -> String {
        guard let p = parts(date) else { return date }
        return "\(weekdays[p.weekday]), \(months[p.month]) \(p.day)"
    }

    /// What a day's chip says and does, read aloud.
    static func spoken(_ day: Day) -> String {
        let when = long(day.date)
        switch day.state {
        case .read: return "\(when): read"
        case .fixed: return "\(when): fixed. Undo"
        case .missed: return "\(when): missed. Mark as read"
        }
    }
}
