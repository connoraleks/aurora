import Foundation

/// A book with a day to finish it by, set by the reader or taken from a club's schedule. The
/// website works out the list (`mergeFinishGoals`) and sends it with the reading stats.
struct FinishGoal: Codable, Hashable, Identifiable {
    struct Club: Codable, Hashable {
        let id: UUID
        let name: String
    }

    let userBookId: UUID
    let bookId: UUID
    /// YYYY-MM-DD
    let finishBy: String
    let remind: Bool
    /// The club whose date this is; nil for the reader's own date.
    let club: Club?

    var id: UUID { userBookId }

    /// "By January 10", or "For Early Birds, January 14" when the date is a club's.
    func label(today: String) -> String {
        let date = FinishPlan.date(finishBy, today: today)
        return club.map { "For \($0.name), \(date)" } ?? "By \(date)"
    }
}

/// What the reader gets through on an average day lately, worked out by the website.
struct DailyAverage: Codable, Hashable {
    let pages: Int
    let minutes: Int
}

/// "Finish a book by a date": what that takes a day, and whether it fits how much you read now.
/// Mirrors src/domain/finish-by.ts; keep the sums and the wording in step.
struct FinishPlan: Hashable {
    enum Unit: String { case pages, minutes, percent }

    /// How far along the reader's copy is, and how long it is.
    struct Copy: Hashable {
        var percent: Double
        var isAudio = false
        var pages: Int?
        var seconds: Int?
    }

    let unit: Unit
    /// Per day, from today to the last day, both included.
    let perDay: Int
    /// "14 pages a day"; on the last day "230 pages today".
    let perDayText: String
    /// Whether what they read now is enough. Nil when there is nothing to compare with.
    let fits: Bool?
    /// "You read about 21 pages a day now, so this fits."
    let paceNote: String?

    /// Nil once the day has passed or the book is done.
    init?(_ copy: Copy, finishBy: String, today: String, average: DailyAverage?) {
        let share = (100 - copy.percent) / 100
        guard share > 0, let between = BuddySchedule.daysBetween(today, finishBy), between >= 0 else { return nil }
        let seconds = copy.seconds.flatMap { $0 > 0 ? $0 : nil }
        let pages = copy.pages.flatMap { $0 > 0 ? $0 : nil }
        let left: Double
        let now: Int
        if copy.isAudio, let seconds {
            unit = .minutes
            left = share * Double(seconds) / 60
            now = average?.minutes ?? 0
        } else if !copy.isAudio, let pages {
            unit = .pages
            left = max(1, (share * Double(pages)).rounded())
            now = average?.pages ?? 0
        } else {
            unit = .percent
            left = share * 100
            now = 0
        }
        // Less a hair, so 28 pages over 2 days that comes out as 14.000000001 stays 14.
        perDay = max(1, Int((left / Double(between + 1) - 1e-9).rounded(.up)))
        perDayText = "\(Self.amount(perDay, unit)) \(between == 0 ? "today" : "a day")"
        guard now > 0 else {
            fits = nil
            paceNote = nil
            return
        }
        fits = now >= perDay
        let pace = "You read about \(Self.amount(now, unit)) a day now"
        if now >= perDay {
            paceNote = "\(pace), so this fits."
        } else {
            let done = BuddySchedule.addDays(today, Int((left / Double(now)).rounded(.up)) - 1)
            paceNote = "\(pace). At that pace you'd finish by \(Self.date(done, today: today))."
        }
    }

    /// "14 pages", "1 minute", "3%".
    static func amount(_ count: Int, _ unit: Unit) -> String {
        if unit == .percent { return "\(count)%" }
        let name = unit == .pages ? "page" : "minute"
        return "\(GoalUnit.grouped(count)) \(name)\(count == 1 ? "" : "s")"
    }

    /// "January 10", with the year only when it is far enough off to wonder which one.
    static func date(_ day: String, today: String) -> String {
        guard let date = BuddySchedule.date(day) else { return day }
        let far = abs(BuddySchedule.daysBetween(today, day) ?? 0) >= 300
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = far ? "MMMM d, yyyy" : "MMMM d"
        return f.string(from: date)
    }

    /// The line under a book on the Goals page: "14 pages a day gets you there".
    static func line(_ plan: FinishPlan?, finishBy: String, today: String) -> String {
        if let plan { return "\(plan.perDayText) gets you there" }
        return finishBy < today ? "That day has passed. Pick a new one." : "Finished"
    }

    /// The latest day a plan can end on: a year out is plenty for one book.
    static func latest(today: String) -> String { BuddySchedule.addDays(today, 366) }
}

extension ShelfEntry {
    /// This copy as a finish plan counts it.
    var planCopy: FinishPlan.Copy {
        .init(percent: progressPercent, isAudio: format == "audiobook", pages: totalPages ?? book.pageCount, seconds: totalSeconds)
    }

    /// Still on the way, so it can have a day to finish it by.
    var canHaveFinishDate: Bool { status == "reading" || status == "want_to_read" }
}
