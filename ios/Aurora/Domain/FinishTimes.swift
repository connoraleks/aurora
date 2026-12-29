import Foundation

/// How fast a book was read, in the two ways the app says it.
///
/// Days to finish compare people: first day to last day, the same for every format, and only on
/// the same book. Pages an hour are the reader's own, from measured or timed time, or an estimate
/// from an Audible screenshot's speed. Who is ranked, and what was measured, the database decides
/// (supabase/migrations/20270409000100_finish_times.sql). This is the wording, the same as
/// `src/domain/finish-times.ts`; change both together.

/// A row of finish_times: someone who finished the book (place, days) or is reading it (day).
struct FinishTime: Decodable, Identifiable, Equatable {
    let userId: UUID
    let username: String
    let displayName: String
    var avatarUrl: String?
    var format: String?
    var place: Int?
    var days: Int?
    /// While they're still reading; a club's list has neither of these.
    var day: Int?
    var progressPercent: Double?

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case username, format, place, days, day
        case userId = "user_id"
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case progressPercent = "progress_percent"
    }
}

/// A row of my_reading_speeds: one of your books, by eye or by ear.
struct BookSpeed: Decodable, Identifiable, Equatable {
    let bookId: UUID
    let title: String
    var coverUrl: String?
    let listening: Bool
    var pages: Double
    var seconds: Double
    var speed: Double?
    let estimated: Bool

    var id: String { "\(bookId)|\(listening)" }

    enum CodingKeys: String, CodingKey {
        case title, listening, pages, seconds, speed, estimated
        case bookId = "book_id"
        case coverUrl = "cover_url"
    }
}

/// A row of my_quickest_reads.
struct QuickRead: Decodable, Identifiable, Equatable {
    let bookId: UUID
    let title: String
    var coverUrl: String?
    let pages: Int
    let days: Int

    var id: UUID { bookId }

    enum CodingKeys: String, CodingKey {
        case title, pages, days
        case bookId = "book_id"
        case coverUrl = "cover_url"
    }
}

enum FinishTimes {
    static let note = "First day to last day, the same for every format."
    static let clubNote = "Shown once the club has met. Each person's clock starts on their own first day."
    static let quickestNote = "Ranked by pages a day, so long and short books compare fairly."
    static let noSpeedYet = "Read or listen in the app, use the reading timer, or log from an Audible screenshot that shows its speed. Your pages an hour show up here."
    /// How many books each list on Stats shows.
    static let speedBooks = 5

    /// "9 days".
    static func daysText(_ days: Int) -> String { Words.counted(days, "day") }

    /// What stands under a name: how they read it.
    static func formatText(_ format: String?) -> String? {
        switch format {
        case "physical": "On paper"
        case "ebook": "Ebook"
        case "audiobook": "Audiobook"
        default: nil
        }
    }

    // MARK: The book's page

    /// "Day 5, on course for 9 days" while you read it. `finishOn` is the day you'd finish at your pace.
    static func courseLine(startedOn: String?, finishOn: String?, today: String) -> String? {
        guard let startedOn, let since = daysBetween(startedOn, today) else { return nil }
        let day = since + 1
        // Months in, the count stops being useful, and says so unkindly.
        guard (1 ... 90).contains(day) else { return nil }
        guard let total = finishOn.flatMap({ daysBetween(startedOn, $0) }).map({ $0 + 1 }), total >= day, total <= 365 else { return "Day \(day)" }
        return "Day \(day), on course for \(daysText(total))"
    }

    /// "Priya finished it in 7 days": the quickest of the others, to read toward.
    static func paceNote(_ times: [FinishTime], me: UUID?) -> (text: String, who: FinishTime)? {
        let done = times.filter { $0.days != nil && $0.userId != me }
        // The first of those that tie, as the list has them.
        guard let who = done.min(by: { $0.days! < $1.days! }), let days = who.days else { return nil }
        let name = Words.firstName(who.displayName)
        let took = days == 1 ? "a day" : daysText(days)
        return (done.count == 1 ? "\(name) finished it in \(took)" : "Quickest so far: \(name), in \(took)", who)
    }

    /// A finished book's heading and the line under it: "Read in 9 days" over "Dec 20 to Dec 28 ·
    /// 7 sittings". Without a start date it says when it was finished. `today` picks when a year shows.
    static func finishedLines(startedOn: String?, finishedOn: String?, eventDays: [String], today: String) -> (title: String, detail: String?) {
        let sittings = Set(eventDays).count
        let sat = sittings > 1 ? "\(sittings) sittings" : nil
        guard let finishedOn else { return ("Finished", sat) }
        let end = BookPageCopy.shortDay(finishedOn, today: today)
        guard let startedOn, let since = daysBetween(startedOn, finishedOn), (0 ..< 3649).contains(since) else { return ("Finished \(end)", sat) }
        let days = since + 1
        // Both in another year: once is enough.
        let start = startedOn.prefix(4) == finishedOn.prefix(4) ? (DateFormatting.monthDay(startedOn) ?? startedOn) : BookPageCopy.shortDay(startedOn, today: today)
        let dates = days == 1 ? end : "\(start) to \(end)"
        return (days == 1 ? "Read in a day" : "Read in \(daysText(days))", [dates, sat].compactMap(\.self).joined(separator: " · "))
    }

    /// Those still reading, under the ranking: "is on day 4, at 71%".
    static func readingLine(day: Int?, percent: Double?) -> String { "is on day \(day ?? 1), at \(Percent.text(percent ?? 0))" }

    /// A club's heading: "Fastest finish: you", "Fastest finish: Ana and Priya" for a tie. Nil with fewer than two.
    static func fastestFinish(_ times: [FinishTime], me: UUID?) -> (title: String, detail: String)? {
        let done = times.filter { $0.days != nil }
        let first = done.filter { $0.place == 1 }
        guard done.count >= 2, let days = first.first?.days else { return nil }
        let names = first.filter { $0.userId == me }.map { _ in "you" } + first.filter { $0.userId != me }.map { Words.firstName($0.displayName) }
        let how = first.count == 1 ? formatText(first[0].format)?.lowercased() : nil
        return (
            names.count > 3 ? "Fastest finish: a tie of \(names.count)" : "Fastest finish: \(Words.listed(names))",
            [daysText(days), how].compactMap(\.self).joined(separator: ", ")
        )
    }

    private static func daysBetween(_ from: String, _ to: String) -> Int? {
        guard let start = DateFormatting.day.date(from: from), let end = DateFormatting.day.date(from: to) else { return nil }
        return Int((end.timeIntervalSince(start) / 86_400).rounded())
    }

    // MARK: Your speed

    /// Pages an hour, whole.
    static func pagesAnHour(_ s: BookSpeed) -> Int { s.seconds > 0 ? Int((s.pages / (s.seconds / 3600)).rounded()) : 0 }

    /// "2×", "1.25×": to the nearest 0.05, the steps players offer.
    static func speedText(_ speed: Double) -> String {
        let hundredths = Int((speed * 20).rounded()) * 5
        let rest = hundredths % 100
        let decimals = rest == 0 ? "" : rest % 10 == 0 ? ".\(rest / 10)" : rest < 10 ? ".0\(rest)" : ".\(rest)"
        return "\(hundredths / 100)\(decimals)×"
    }

    /// "about 62" for an estimate, else "43".
    static func speedValue(_ s: BookSpeed) -> String { (s.estimated ? "about " : "") + Words.formatCount(pagesAnHour(s)) }

    /// "357 pages in 7h 0m", or where an estimate comes from.
    static func speedDetail(_ s: BookSpeed) -> String {
        if s.estimated { return "Estimate, from \(speedText(s.speed ?? 1)) in your last screenshot" }
        let minutes = Int(s.seconds) / 60
        let time = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
        let at = s.listening ? s.speed.map { ", at \(speedText($0))" } ?? "" : ""
        return "\(Words.counted(max(1, Int(s.pages.rounded())), "page")) in \(time)\(at)"
    }

    /// What the number counts: "pages an hour, reading", or "pages an hour, listening at 2×".
    static func speedLabel(listening: Bool, speed: Double?) -> String {
        listening ? "pages an hour, listening" + (speed.map { " at \(speedText($0))" } ?? "") : "pages an hour, reading"
    }

    /// Your speed over all your books, by eye and by ear. By ear, measured time wins; with none,
    /// it's the estimate from your latest screenshot (rows come latest first).
    static func overall(_ rows: [BookSpeed]) -> (reading: BookSpeed?, listening: BookSpeed?) {
        func sum(_ list: [BookSpeed]) -> BookSpeed? {
            guard var all = list.first else { return nil }
            all.pages = list.reduce(0) { $0 + $1.pages }
            all.seconds = list.reduce(0) { $0 + $1.seconds }
            let known = list.filter { $0.speed != nil }
            let heard = known.reduce(0) { $0 + $1.seconds }
            all.speed = heard > 0 ? known.reduce(0) { $0 + $1.speed! * $1.seconds } / heard : nil
            return all
        }
        let heard = rows.filter(\.listening)
        return (sum(rows.filter { !$0.listening }), sum(heard.filter { !$0.estimated }) ?? heard.first)
    }

    /// "89 a day".
    static func pagesADay(pages: Int, days: Int) -> String { "\(Words.formatCount(max(1, Int((Double(pages) / Double(max(1, days))).rounded())))) a day" }

    /// "357 pages in 4 days".
    static func quickDetail(pages: Int, days: Int) -> String { "\(Words.counted(pages, "page")) in \(daysText(days))" }
}
