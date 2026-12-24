import Foundation

/// What `GET /api/v1/stats` returns: the reader's streaks, weekly and yearly totals,
/// heatmap, goal pace and time-left estimates. Computed on the server so the website
/// and the app agree to the day.
struct ReadingStats: Codable {
    struct Streaks: Codable {
        let current: Int
        let longest: Int
        let atRisk: Bool
    }

    struct PeriodTotals: Codable {
        let pages: Int
        let seconds: Int
        let activeDays: Int
    }

    struct DayActivity: Codable, Identifiable {
        let date: String
        let pages: Int
        let seconds: Int
        /// Listening as pages: the share of the audiobook heard times the book's page count
        /// (nil from an older website).
        var listenedPages: Int? = nil
        let percent: Double
        /// Time read and listened, in minutes (nil from an older website).
        var minutes: Int? = nil
        var id: String { date }

        /// Anything read or listened to, a timed sitting that didn't move the place included (mirrors `readOnDay`).
        var wasRead: Bool { effort > 0 || (minutes ?? 0) > 0 }

        /// Pages read plus pages listened, else percent points (mirrors `dayEffort`).
        var effort: Double {
            let effort = Double(pages) + Double(listenedPages ?? 0)
            return effort > 0 ? effort : percent
        }
    }

    struct YearSummary: Codable {
        let year: Int
        let pages: Int
        let seconds: Int
        let activeDays: Int
        let booksFinished: Int
        /// Single comic issues, counted apart from books (nil from an older website).
        let issuesFinished: Int?
        let finishedPages: Int
        let finishedSeconds: Int
        let finishedByMonth: [Int]
        let didNotFinish: Int
    }

    struct HeatmapCell: Codable, Identifiable {
        let date: String
        let level: Int
        let day: DayActivity?
        let future: Bool
        var id: String { date }
    }

    struct AllTime: Codable {
        let pages: Int
        let seconds: Int
        let activeDays: Int
        let booksFinished: Int
        let issuesFinished: Int?
    }

    struct GoalPace: Codable {
        let target: Int
        let finished: Int
        let percent: Int
        let delta: Int
        let status: String
        let perMonthNeeded: Double
        /// Days left in the year after today (missing from older servers).
        var daysLeft: Int?
        /// "books", "pages" or "hours" (missing from older servers, where every goal counts books).
        var unit: String?

        var goalUnit: GoalUnit { unit.flatMap(GoalUnit.init(rawValue:)) ?? .books }

        /// "3 of 24 books", "1,200 of 5,000 pages".
        var countText: String { goalUnit.progress(done: finished, target: target) }

        /// Mirrors `describeGoalPace` on the web.
        var description: String {
            let n = GoalUnit.grouped
            switch status {
            case "done":
                return finished > target ? "Goal smashed, \(n(finished - target)) over." : "Goal reached!"
            case "ahead":
                return "\(n(delta)) \(goalUnit.name(delta)) ahead of schedule"
            case "behind":
                let left = target - finished
                // In the last month "22 behind" and "13.5 a month" read oddly; say what's left instead.
                if perMonthNeeded >= Double(left) {
                    guard let daysLeft else { return "\(n(left)) to go before the year ends." }
                    let days = daysLeft == 0 ? "last day of the year" : "\(daysLeft) \(daysLeft == 1 ? "day" : "days") left"
                    return "\(n(left)) to go, \(days)."
                }
                return "\(n(-delta)) \(goalUnit.name(-delta)) behind pace. About \(formatted(perMonthNeeded)) a month gets you there."
            default:
                return "Right on track"
            }
        }

        private func formatted(_ value: Double) -> String {
            value == value.rounded() ? GoalUnit.grouped(Int(value)) : String(format: "%.1f", value)
        }
    }

    struct FinishEstimate: Codable {
        let remaining: String
        let percentPerDay: Double?
        let daysLeft: Int?
        let finishDate: String?

        /// Mirrors `describeFinish` on the web: "Done by Saturday at your pace".
        func finishText(today: String) -> String? {
            guard let daysLeft, let finishDate else { return nil }
            if daysLeft <= 0 || finishDate == today { return "Could finish today" }
            if daysLeft == 1 { return "Could finish tomorrow" }
            guard let date = DateFormatting.day.date(from: finishDate) else { return nil }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = daysLeft < 7 ? "EEEE" : "EEE, MMM d"
            return "Done by \(formatter.string(from: date)) at your pace"
        }
    }

    let timeZone: String
    let today: String
    let streaks: Streaks
    let thisWeek: PeriodTotals
    let lastSevenDays: [DayActivity]
    let year: YearSummary
    let heatmap: [[HeatmapCell]]
    let allTime: AllTime
    let hasActivity: Bool
    /// The year's goal when it counts books (all an older server sends).
    let goal: GoalPace?
    /// The year's goal in its own unit: books, pages or hours.
    var yearGoal: GoalPace?
    /// In December, next year and the goal set for it so far (older servers send none).
    var upcomingGoal: UpcomingGoal?
    /// By shelf entry id.
    let estimates: [String: FinishEstimate]
    /// Today, this week and streak rings (older servers send none).
    let rings: [DailyRing]?
    let dailyGoal: Int?
    /// What the Today ring counts: "pages" or "minutes" (older servers send neither: pages).
    var dailyGoalUnit: String?
    /// Minutes a day when the Today ring counts time read.
    var dailyGoalMinutes: Int?
    /// Reading days a week that close the week ring (older servers send none: five).
    var weekDaysGoal: Int?
    /// The past week, read, fixed or missed, and how many fixes are left (older servers send none).
    var streakFix: StreakFix.Week?

    /// Books with a day to finish them by, soonest first (older servers send none).
    var finishGoals: [FinishGoal]?
    /// Shelves whose books the reader wants to read, in the order they were set (older servers send none).
    var shelfGoals: [ShelfGoal]?
    /// The goal to read a little more a day, if there is one.
    var paceGoal: PaceGoal?
    /// The last four weeks, oldest first, up to today (older servers send none).
    var weekAverages: [PaceGoal.Week]?
    /// What the reader gets through on an average day lately (older servers send none).
    var dailyAverage: DailyAverage?

    /// This year's goal, whatever it counts.
    var currentGoal: GoalPace? { yearGoal ?? goal }

    func estimate(for shelfEntryId: UUID) -> FinishEstimate? {
        estimates[shelfEntryId.uuidString.lowercased()]
    }
}

enum DateFormatting {
    /// YYYY-MM-DD, parsed as midnight UTC. Format the result in UTC (see monthDay), never in the
    /// device zone, or the day shifts back one west of Greenwich.
    static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// "Jan 14" for a YYYY-MM-DD day. The day parses as midnight UTC, so it must be shown in UTC
    /// too: the device's own zone would show the day before anywhere west of Greenwich.
    static func monthDay(_ day: String) -> String? {
        guard let date = DateFormatting.day.date(from: String(day.prefix(10))) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "MMM d"
        return f.string(from: date)
    }

    /// "Thursday", for the streak line and VoiceOver.
    static func weekdayName(_ day: String) -> String {
        guard let date = day.date else { return day }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "EEEE"
        return f.string(from: date)
    }

    static func weekdayLetter(_ day: String) -> String {
        guard let date = day.date else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "EEEEE"
        return f.string(from: date)
    }

    /// "40 pages · 1h 5m listened", mirroring `describeAmount`.
    static func amount(pages: Int, seconds: Int) -> String {
        var parts: [String] = []
        if pages > 0 { parts.append("\(pages.formatted()) \(pages == 1 ? "page" : "pages")") }
        if seconds > 0 { parts.append("\(hours(seconds)) listened") }
        return parts.isEmpty ? "Nothing logged" : parts.joined(separator: " · ")
    }

    /// "12h", "3h 20m", "45m", mirroring `formatHours`.
    static func hours(_ seconds: Int) -> String {
        let m = Int((Double(seconds) / 60).rounded())
        if m < 60 { return "\(m)m" }
        let h = m / 60
        let rest = m % 60
        return h >= 10 || rest == 0 ? "\(h)h" : "\(h)h \(rest)m"
    }
}

private extension String {
    var date: Date? { DateFormatting.day.date(from: self) }
}
