import Foundation

/// "Read a little more": raise how much you read on an average day, from what you read now to a
/// bit above it, by a day you pick. Mirrors src/domain/pace-goal.ts; keep the wording in step.
/// The website sends the goal and the weeks with the reading stats.
struct PaceGoal: Codable, Hashable {
    enum Unit: String, Codable, Hashable {
        case pages, minutes

        /// The most a goal can ask for in a day.
        var max: Int { self == .pages ? 500 : 1440 }
        var plan: FinishPlan.Unit { self == .pages ? .pages : .minutes }
    }

    let unit: Unit
    /// What you read on an average day when you set it.
    let from: Int
    let target: Int
    /// YYYY-MM-DD
    let endsOn: String

    /// Pages and minutes on an average day of one week.
    struct Week: Codable, Hashable, Identifiable {
        /// The week's last day, YYYY-MM-DD.
        let endsOn: String
        let pages: Int
        let minutes: Int

        var id: String { endsOn }

        func amount(_ unit: Unit) -> Int { unit == .pages ? pages : minutes }

        /// "Dec 10", or "Now" for the week up to today.
        func label(today: String) -> String {
            if endsOn >= today { return "Now" }
            return DateFormatting.monthDay(endsOn) ?? endsOn
        }
    }

    /// How it's going: the last seven days' average against where you started and the goal.
    struct Progress: Hashable {
        /// "21 pages a day, up from 18"
        let headline: String
        /// "Your goal is 22 by January 31."
        let detail: String
        let reached: Bool
        /// The day has passed: time for a new one.
        let over: Bool
    }

    func progress(now: Int, today: String) -> Progress {
        let amount = "\(FinishPlan.amount(now, unit.plan)) a day"
        let headline = now > from
            ? "\(amount), up from \(Words.formatCount(from))"
            : now == from
                ? "\(amount), right where you started"
                : "\(amount) this past week. You started at \(Words.formatCount(from))."
        let reached = now >= target
        let over = endsOn < today
        let goal = Words.formatCount(target)
        let by = FinishPlan.date(endsOn, today: today)
        let detail = reached
            ? "You reached your goal of \(goal)."
            : over ? "Your goal was \(goal) by \(by). Ready for a new one?" : "Your goal is \(goal) by \(by)."
        return Progress(headline: headline, detail: detail, reached: reached, over: over)
    }

    /// What a new goal counts: the same as the daily goal, unless only the other has been logged lately.
    static func startingUnit(usual: Unit, average: DailyAverage) -> Unit {
        let other: Unit = usual == .pages ? .minutes : .pages
        return average.amount(usual) == 0 && average.amount(other) > 0 ? other : usual
    }

    /// A fifth above what you read now, one more at least.
    static func suggestTarget(average: Int, unit: Unit) -> Int {
        Swift.min(unit.max, Swift.max(average + 1, Int((Double(average) * 1.2).rounded())))
    }

    /// The end of this month, or of the next when that is less than three weeks away.
    static func suggestEnd(today: String) -> String {
        let end = monthEnd(today)
        let left = BuddySchedule.daysBetween(today, end) ?? 0
        return left >= 21 ? end : monthEnd(BuddySchedule.addDays(end, 1))
    }

    private static func monthEnd(_ day: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        guard let date = DateFormatting.day.date(from: day), let month = calendar.dateInterval(of: .month, for: date) else { return day }
        return BuddySchedule.addDays(DateFormatting.day.string(from: month.end), -1)
    }
}

extension DailyAverage {
    func amount(_ unit: PaceGoal.Unit) -> Int { unit == .pages ? pages : minutes }
}
