import Foundation

/// What a yearly goal counts: books finished, pages read (listening counts as the pages
/// heard) or hours listened. Mirrors `GoalUnit` and `GOAL_LIMITS` in src/domain/stats.ts.
enum GoalUnit: String, Codable, CaseIterable, Identifiable {
    case books, pages, hours

    var id: String { rawValue }

    /// The most a goal can ask for (the database checks the same).
    var max: Int {
        switch self {
        case .books: 1000
        case .pages: 500_000
        case .hours: 5000
        }
    }

    /// What the editor suggests first.
    var suggest: Int {
        switch self {
        case .books: 12
        case .pages: 5000
        case .hours: 100
        }
    }

    /// How much one tap of the editor's stepper adds.
    var step: Int {
        switch self {
        case .books: 1
        case .pages: 250
        case .hours: 5
        }
    }

    var label: String {
        switch self {
        case .books: "Books"
        case .pages: "Pages"
        case .hours: "Hours"
        }
    }

    /// "book" or "books", "page" or "pages", "hour" or "hours".
    func name(_ count: Int) -> String {
        count == 1 ? String(rawValue.dropLast()) : rawValue
    }

    /// What the goal counts, under the editor.
    var hint: String {
        switch self {
        case .books: "Counts books marked finished this year."
        case .pages: "Counts pages you read, plus listening counted as the pages you heard."
        case .hours: "Counts hours you read with the timer or listen to audiobooks."
        }
    }

    /// "1,234"
    static func grouped(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    /// "3 of 24 books", "1,200 of 5,000 pages", "0 of 1 hour". Mirrors `goalCount` on the web.
    func progress(done: Int, target: Int) -> String {
        "\(Self.grouped(done)) of \(Self.grouped(target)) \(name(target))"
    }
}

/// A yearly goal as the reader set it: so many of a unit.
struct YearGoalChoice: Equatable {
    var unit: GoalUnit
    var target: Int

    /// "30 books", "5,000 pages"
    var text: String { "\(GoalUnit.grouped(target)) \(unit.name(target))" }
}

/// Next year's goal, which can be set ahead from December 1: the year, and the goal set for
/// it so far. Mirrors `UpcomingGoal` and `upcomingGoalYear` in src/domain/stats.ts.
struct UpcomingGoal: Codable, Equatable {
    struct Goal: Codable, Equatable {
        let unit: String
        let target: Int
    }

    let year: Int
    let goal: Goal?

    /// The goal set for that year, if one is (and this build knows its unit).
    var choice: YearGoalChoice? {
        guard let goal, let unit = GoalUnit(rawValue: goal.unit) else { return nil }
        return YearGoalChoice(unit: unit, target: goal.target)
    }

    /// The year whose goal can be set ahead on `today` (YYYY-MM-DD): next year all through
    /// December, when this year has too little left to plan for. Otherwise none.
    static func year(on today: String) -> Int? {
        guard today.dropFirst(5).prefix(2) == "12", let year = Int(today.prefix(4)) else { return nil }
        return year + 1
    }
}

/// Someone's goal for a year and how far along it is, as `reader_goal` reports it.
struct YearGoalProgress: Equatable {
    var year: Int
    var unit: GoalUnit
    var target: Int
    var done: Int

    /// 0 to 1, for a ring.
    var fraction: Double { min(1, Double(done) / Double(max(1, target))) }
    /// Whole percent, rounded down like reading progress.
    var percent: Int { min(100, done * 100 / max(1, target)) }
    /// "3 of 24 books", "1,200 of 5,000 pages".
    var countText: String { unit.progress(done: done, target: target) }
    /// What fits inside a small ring: the count of books, or how far along pages and hours are.
    var ringText: String { unit == .books ? "\(done)" : "\(percent)%" }
}

/// Reading days a week that close the week ring. Mirrors src/domain/rings.ts.
enum WeekDaysGoal {
    static let standard = 5
    static let range = 1 ... 7
}
