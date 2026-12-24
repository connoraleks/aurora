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

/// A year whose goal can be set, with the goal it has: this year, and in December next year too.
struct GoalYear: Identifiable, Equatable {
    let year: Int
    var goal: YearGoalChoice?
    /// Next year, set ahead: nothing counts toward it until January 1.
    var startsLater = false

    var id: Int { year }
}

extension [GoalYear] {
    /// The one to show first: this year's goal, or next year's when it can be set and this year
    /// has none. Mirrors `goalYearFirst` in src/domain/stats.ts.
    var firstShown: GoalYear? { first { $0.goal != nil } ?? last }

    /// "30 books", or "30 books in 2026" while two years can be set. "Not set" with no goal.
    var summary: String {
        guard let shown = firstShown, let goal = shown.goal else { return "Not set" }
        return count > 1 ? "\(goal.text) in \(String(shown.year))" : goal.text
    }
}

/// What the goal editor holds for one year before it is saved.
struct GoalDraft: Equatable {
    private(set) var unit: GoalUnit
    var target: Int
    private let saved: YearGoalChoice?

    init(_ saved: YearGoalChoice?) {
        self.saved = saved
        unit = saved?.unit ?? .books
        target = saved?.target ?? GoalUnit.books.suggest
    }

    /// A number that suits books makes no sense for pages: each unit starts from its own
    /// suggestion, or from the goal already set in it.
    mutating func count(in unit: GoalUnit) {
        guard unit != self.unit else { return }
        self.unit = unit
        target = saved?.unit == unit ? (saved?.target ?? unit.suggest) : unit.suggest
    }

    /// What was typed, kept inside what the unit allows.
    var choice: YearGoalChoice { YearGoalChoice(unit: unit, target: Swift.min(unit.max, Swift.max(1, target))) }

    /// Whether it differs from what the year started with.
    var isChanged: Bool { self != GoalDraft(saved) }

    /// The years Save writes: every one that was changed. With no change it is the one on screen,
    /// which takes the suggested number; a year you only looked at never gets a goal.
    static func yearsToSave(_ drafts: [Int: GoalDraft], shown: Int) -> [Int] {
        let changed = drafts.filter(\.value.isChanged).keys.sorted()
        return changed.isEmpty ? [shown] : changed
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
