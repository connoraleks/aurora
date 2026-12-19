import Foundation

/// A buddy read's dates and weekly schedule: "Split it into weeks" turns a start and finish
/// date into weeks that each cover a stretch of the book, by chapter when the book has a
/// chapter list, else by page, else by percent. The database stores the weeks and sends each
/// week's reminder. Mirrors src/domain/buddy-schedule.ts (same cases in both tests).
enum BuddySchedule {
    static let maxWeeks = 52
    static let labelMax = 80

    struct Week: Codable, Hashable {
        /// "Chapters 1–6", "Pages 1–84", "To 25%".
        var label: String
        /// Where readers should be when the week ends, as a percent of the book.
        var toPercent: Double
        /// Date-only, YYYY-MM-DD.
        var startsOn: String
        var endsOn: String

        enum CodingKeys: String, CodingKey {
            case label
            case toPercent = "to_percent"
            case startsOn = "starts_on"
            case endsOn = "ends_on"
        }

        init(label: String, toPercent: Double, startsOn: String, endsOn: String) {
            self.label = label
            self.toPercent = toPercent
            self.startsOn = startsOn
            self.endsOn = endsOn
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            label = try c.decode(String.self, forKey: .label)
            toPercent = try c.decode(Double.self, forKey: .toPercent)
            startsOn = String(try c.decode(String.self, forKey: .startsOn).prefix(10))
            endsOn = String(try c.decode(String.self, forKey: .endsOn).prefix(10))
        }
    }

    struct Chapter: Hashable {
        var title: String
        /// Where the chapter ends, as a percent of the book.
        var endPercent: Double
    }

    enum Standing { case done, now, behind, later }

    private static var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    static func date(_ day: String) -> Date? { DateFormatting.day.date(from: String(day.prefix(10))) }
    static func day(_ date: Date) -> String { DateFormatting.day.string(from: date) }

    static func addDays(_ day: String, _ n: Int) -> String {
        guard let d = date(day), let moved = utc.date(byAdding: .day, value: n, to: d) else { return day }
        return Self.day(moved)
    }

    /// Whole days from a to b (b - a).
    static func daysBetween(_ a: String, _ b: String) -> Int? {
        guard let x = date(a), let y = date(b) else { return nil }
        return utc.dateComponents([.day], from: x, to: y).day
    }

    /// How many weeks a start and finish date make: a week per started 7 days, 1 to 52.
    static func weekCount(startsOn: String, endsOn: String) -> Int {
        guard let between = daysBetween(startsOn, endsOn), between >= 0 else { return 0 }
        return min(maxWeeks, Int((Double(between + 1) / 7).rounded(.up)))
    }

    private static func clip(_ label: String) -> String {
        label.count <= labelMax ? label : String(label.prefix(labelMax - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// "Chapter 4", "Chapters 1–6", or "Prologue – Chapter 3" when the titles aren't numbered.
    static func chapterRangeLabel(_ first: String, _ last: String) -> String {
        let a = Chapters.key(first)
        let b = Chapters.key(last)
        if a.hasPrefix("ch:"), b.hasPrefix("ch:") {
            return a == b ? "Chapter \(a.dropFirst(3))" : "Chapters \(a.dropFirst(3))–\(b.dropFirst(3))"
        }
        let f = first.trimmingCharacters(in: .whitespaces)
        let l = last.trimmingCharacters(in: .whitespaces)
        return clip(first == last ? f : "\(f) – \(l)")
    }

    /// For each week, the index of the last chapter it covers: as even as the chapters allow.
    private static func chapterBreaks(_ chapters: [Chapter], weeks: Int) -> [Int] {
        var breaks: [Int] = []
        var prev = -1
        for w in 0 ..< weeks {
            if w == weeks - 1 {
                breaks.append(chapters.count - 1)
                break
            }
            let target = Double(w + 1) / Double(weeks) * 100
            // Leave at least one chapter for each week still to come.
            let last = chapters.count - (weeks - w)
            var best = prev + 1
            if prev + 1 <= last {
                for i in (prev + 1) ... last where abs(chapters[i].endPercent - target) < abs(chapters[best].endPercent - target) {
                    best = i
                }
            }
            breaks.append(best)
            prev = best
        }
        return breaks
    }

    private static func round2(_ n: Double) -> Double { (n * 100).rounded() / 100 }

    /// Split the book across the weeks between two dates. Chapters win when there are at least
    /// as many as weeks; then pages when the page count is known; else even percents.
    static func split(startsOn: String, endsOn: String, chapters: [Chapter] = [], pageCount: Int? = nil) -> [Week] {
        let n = weekCount(startsOn: startsOn, endsOn: endsOn)
        guard n > 0 else { return [] }
        let dates = (0 ..< n).map { i in
            (addDays(startsOn, i * 7), i == n - 1 ? endsOn : addDays(startsOn, i * 7 + 6))
        }
        if chapters.count >= n {
            let breaks = chapterBreaks(chapters, weeks: n)
            return breaks.enumerated().map { i, end in
                let start = i == 0 ? 0 : breaks[i - 1] + 1
                return Week(
                    label: chapterRangeLabel(chapters[start].title, chapters[end].title),
                    toPercent: i == n - 1 ? 100 : round2(min(100, max(0, chapters[end].endPercent))),
                    startsOn: dates[i].0, endsOn: dates[i].1
                )
            }
        }
        let pages = pageCount.flatMap { $0 >= n ? $0 : nil }
        var fromPage = 1
        return dates.enumerated().map { i, d in
            let pct = i == n - 1 ? 100 : round2(Double(i + 1) / Double(n) * 100)
            if let pages {
                let toPage = i == n - 1 ? pages : max(fromPage, Int((pct / 100 * Double(pages)).rounded()))
                let label = fromPage == toPage ? "Page \(toPage)" : "Pages \(fromPage)–\(toPage)"
                fromPage = toPage + 1
                return Week(label: label, toPercent: pct, startsOn: d.0, endsOn: d.1)
            }
            return Week(label: i == n - 1 ? "To the end" : "To \(Int(pct.rounded(.down)))%", toPercent: pct, startsOn: d.0, endsOn: d.1)
        }
    }

    /// The week that holds `today` (YYYY-MM-DD), or nil before the first and after the last.
    static func currentWeek(_ weeks: [Week], today: String) -> Int? {
        weeks.firstIndex { $0.startsOn <= today && today <= $0.endsOn }
    }

    /// "Jan 5 – Feb 1", "From Jan 5", "Finish by Feb 1", or nil without dates.
    static func datesLine(startsOn: String?, endsOn: String?) -> String? {
        let s = startsOn.flatMap(DateFormatting.monthDay)
        let e = endsOn.flatMap(DateFormatting.monthDay)
        switch (s, e) {
        case let (s?, e?): return "\(s) – \(e)"
        case let (s?, nil): return "From \(s)"
        case let (nil, e?): return "Finish by \(e)"
        default: return nil
        }
    }

    /// Under a week: where the viewer stands against it.
    static func standing(_ week: Week, myPercent: Double?, today: String) -> Standing {
        if let p = myPercent, p >= week.toPercent { return .done }
        if today > week.endsOn { return .behind }
        if today >= week.startsOn { return .now }
        return .later
    }

    /// Today as YYYY-MM-DD in the phone's own time zone.
    static func localToday(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now)
    }
}
