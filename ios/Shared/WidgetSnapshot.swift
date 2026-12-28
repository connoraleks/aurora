import Foundation

/// What the app hands its widgets: a small, self-contained picture of the reader's shelf and
/// stats, written to the shared App Group after every sync. The widgets only read this file,
/// so they never sign in or touch the network. Compiled into both the app and the widget extension.
struct WidgetSnapshot: Codable, Equatable {
    struct Book: Codable, Equatable, Identifiable {
        /// The Aurora shelf entry id.
        let id: UUID
        let bookId: UUID
        let title: String
        let authors: [String]
        /// 0–100.
        var percent: Double
        /// "4h 30m left", "120 pages left" (from the stats API).
        var remaining: String?
        /// "Done by Saturday at your pace".
        var finishText: String?
        /// File name inside the App Group's covers folder.
        let coverFile: String?
        /// "physical", "ebook", "audiobook" or "comic" (nil in snapshots from older builds).
        var format: String? = nil
        /// The reader's copy: pages, or audiobook length in seconds (for the widget's log buttons).
        var totalPages: Int? = nil
        var totalSeconds: Int? = nil
        /// Pages the book counts as (the reader's copy, else the catalog's), so listening fills
        /// today's ring by the share of the book heard.
        var pageCount: Int? = nil
        /// The cover's average colour, "#RRGGBB" (for glows).
        var tint: String? = nil
        /// The cover's main colour, "#RRGGBB" (for its spine on the bookshelf; see `SpineColour`).
        var spineTint: String? = nil
        /// The genre it shelves under (its spine's type style), and its spine's colors as the
        /// Library draws them. Nil in snapshots from older builds, or when not known yet.
        var genre: String? = nil
        var spinePalette: Spines.Palette? = nil
        /// "Book 2 · The Ashfall Cycle", or just the series name when its number isn't known.
        var series: String? = nil
        /// The Library's key for its series, whose books' spines match (nil in snapshots from older builds).
        var seriesKey: String? = nil
        /// Where each chapter starts and ends (for the Cover widget's chapter line). Nil when the
        /// book has no chapter list yet.
        var chapters: [ChapterMark]? = nil
        /// The length of the audiobook the chapters' audio times come from (nil when they carry
        /// none), so a shared Audible screenshot can be placed without the network (AudibleShare).
        var audioSeconds: Int? = nil

        var authorLine: String { authors.joined(separator: ", ") }

        /// The page the reader is on, from their percent and the copy's length.
        var currentPage: Int? { totalPages.map { Int((percent / 100 * Double($0)).rounded()) } }
        var currentSeconds: Int? { totalSeconds.map { Int((percent / 100 * Double($0)).rounded()) } }
        var isAudio: Bool { format == "audiobook" }

        /// Pages that `percentPoints` of this book counts as on the daily ring (300 when the page
        /// count is unknown, as on the website).
        func pages(forPercent percentPoints: Double) -> Int {
            let total = (pageCount ?? 0) > 0 ? Double(pageCount!) : 300
            return Int((percentPoints / 100 * total).rounded())
        }
    }

    /// One chapter, as a share of the book (0–100); audiobook times when the reader's narration
    /// matches the chapter list's.
    struct ChapterMark: Codable, Equatable {
        let title: String
        let start: Double
        let end: Double
        var audioStart: Int? = nil
        var audioEnd: Int? = nil
    }

    /// One of the three daily rings ("today" in pages or minutes, "week" in days, "streak" in days).
    struct Ring: Codable, Equatable {
        let key: String
        let label: String
        var value: Int
        let target: Int
        let caption: String
        /// The Today ring's unit: "minutes" when it counts time read, else pages.
        var unit: String? = nil
        var countsMinutes: Bool { unit == "minutes" }

        var fraction: Double { target > 0 ? min(1, max(0, Double(value) / Double(target))) : 0 }
        var closed: Bool { value >= target }
    }

    /// The last log made from a widget, so the widget can say "Logged 10 pages · Undo" and put
    /// things back.
    struct LastLog: Codable, Equatable {
        let logId: UUID
        let entryId: UUID
        /// "Logged 10 pages".
        let text: String
        let at: Date
        /// The saved `progress_events` row, once it reached the server.
        var eventId: Int?
        let before: Book
        let beforeIndex: Int
        let beforeStreak: Streak?
        let beforeRings: [Ring]?
        /// Nil in logs from older builds.
        var beforeDays: [Day]? = nil
    }

    /// One day's reading, as on the Stats page.
    struct Day: Codable, Equatable {
        /// The reader's YYYY-MM-DD.
        let date: String
        var pages: Int
        var seconds: Int
        /// Percent points logged on copies with no length.
        var percent: Double
        /// Listening as pages (the share of the book heard times its page count); nil in older snapshots.
        var listenedPages: Int? = nil
        /// Marked as read afterwards to keep the streak ("Missed a day?"); nil in older snapshots.
        var fixed: Bool? = nil

        /// Pages read plus pages listened, else percent points (the app's `effort`).
        var effort: Double {
            let effort = Double(pages) + Double(listenedPages ?? 0)
            return effort > 0 ? effort : percent
        }

        var isActive: Bool { pages > 0 || seconds > 0 || percent > 0 }

        /// The day keeps the streak going: read, or fixed. A fixed day is never blank on a widget,
        /// but it adds no pages and isn't a reading day (`isActive`), as everywhere in the app.
        var keepsStreak: Bool { isActive || fixed == true }
    }

    /// The last seven days and the week so far (weeks start on Monday, as on the Stats page).
    struct Week: Equatable {
        /// Seven days ending on the day asked for, oldest first. Days with nothing logged are zeros.
        let days: [Day]
        /// Since Monday.
        let pages: Int
        let seconds: Int
        let activeDays: Int

        /// What VoiceOver says for the seven days: "Read 5 of the last 7 days, and 1 more marked as read".
        var spoken: String {
            let fixed = days.filter { $0.keepsStreak && !$0.isActive }.count
            return "Read \(days.filter(\.isActive).count) of the last 7 days" + (fixed > 0 ? ", and \(fixed) more marked as read" : "")
        }

        /// "84" + "pages", "2h 10m" + "listened", or "3" + "days": pages when any were logged,
        /// else listening time (as the Stats page's This week tile), else the days read.
        var headline: (value: String, unit: String) {
            if pages > 0 { return ("\(pages)", pages == 1 ? "page" : "pages") }
            if seconds >= 30 { return (WidgetSnapshot.duration(seconds), "listened") }
            return ("\(activeDays)", activeDays == 1 ? "day" : "days")
        }

        /// "84 pages · 2h 10m listened", or "Nothing logged yet".
        var summary: String {
            var parts: [String] = []
            if pages > 0 { parts.append("\(pages) \(pages == 1 ? "page" : "pages")") }
            if seconds >= 30 { parts.append("\(WidgetSnapshot.duration(seconds)) listened") }
            if parts.isEmpty, activeDays > 0 { parts.append("\(activeDays) \(activeDays == 1 ? "day" : "days") read") }
            return parts.isEmpty ? "Nothing logged yet" : parts.joined(separator: " · ")
        }
    }

    /// A book on the bookshelf widget.
    struct Spine: Codable, Equatable {
        let title: String
        /// The cover's main colour, "#RRGGBB" (see `SpineColour.dominant`).
        let tint: String?
        /// What the Library's Spines view draws the book from: the author, how many pages it has,
        /// its genre and its cover's colors. Nil in snapshots from older builds, or when not known.
        var author: String? = nil
        var pages: Int? = nil
        var genre: String? = nil
        var palette: Spines.Palette? = nil
        /// The Aurora shelf entry id, so one book on several shelves is kept once.
        var id: UUID? = nil
        /// Its small cover in the App Group's covers folder, for a shelf of covers. The file
        /// follows a moment after the snapshot, or not at all when the cover can't be loaded.
        var coverFile: String? = nil
        /// YYYY-MM-DD.
        var finishedOn: String? = nil
        /// Its series (the Library's key for it), whose books' spines match, and its number there.
        var series: String? = nil
        var seriesPlace: Double? = nil

        /// The title as printed down the spine: the main title, without a subtitle or a series
        /// note ("Mistborn: The Final Empire" is "Mistborn"; "Carl (Dungeon Crawler Carl, #1)" is "Carl").
        var spineTitle: String { WidgetSnapshot.spineTitle(title) }
    }

    struct Goal: Codable, Equatable {
        let year: Int
        let target: Int
        let finished: Int
        /// "2 books ahead of schedule".
        let paceText: String
        /// "books", "pages" or "hours"; nil (a snapshot from an older build) means books.
        var unit: String? = nil

        /// The goal counts finished books, which the year's shelf can draw as spines.
        var countsBooks: Bool { unit == nil || unit == "books" }

        /// "book" or "books", "page" or "pages", "hour" or "hours".
        func unitName(_ count: Int) -> String {
            let plural = unit ?? "books"
            return count == 1 ? String(plural.dropLast()) : plural
        }

        /// Whole percent of the goal, rounded down and capped at 100.
        var percent: Int { target > 0 ? min(100, finished * 100 / target) : 0 }

        /// What a ring's middle says: the count of books, or how far along pages and hours are.
        var headline: String { countsBooks ? "\(finished)" : "\(percent)%" }

        /// The target in a few characters: "24", "5K", "12.5K", "500K".
        var shortTarget: String {
            guard target >= 1000 else { return "\(target)" }
            let tenths = target / 100
            return tenths % 10 == 0 ? "\(tenths / 10)K" : "\(tenths / 10).\(tenths % 10)K"
        }

        /// "of 24", "of 5K pages": the line under the headline.
        var ofTarget: String { countsBooks ? "of \(target)" : "of \(shortTarget) \(unitName(target))" }

        /// "18 of 24 books this year", "8,840 of 10,000 pages this year", for VoiceOver.
        var spoken: String {
            "\(Words.formatCount(finished)) of \(Words.formatCount(target)) \(unitName(target)) this year"
        }
    }

    struct Streak: Codable, Equatable {
        /// Current streak as of `day`.
        let current: Int
        /// True when `current` doesn't count `day` yet (nothing logged that day).
        let atRisk: Bool
        /// The reader's YYYY-MM-DD when the stats were computed.
        let day: String
        /// The longest streak so far (nil in snapshots from older builds).
        var longest: Int? = nil

        /// The streak as it stands on `date`: it survives into the next day (at risk), and
        /// breaks once a whole day passes with nothing logged.
        func value(on date: Date, calendar: Calendar = .current) -> (current: Int, atRisk: Bool) {
            guard let then = Streak.dayFormatter.date(from: day) else { return (current, atRisk) }
            let start = calendar.startOfDay(for: then)
            let now = calendar.startOfDay(for: date)
            let days = calendar.dateComponents([.day], from: start, to: now).day ?? 0
            switch days {
            case ...0: return (current, atRisk)
            case 1: return atRisk ? (0, false) : (current, current > 0)
            default: return (0, false)
            }
        }

        static var dayFormatter: DateFormatter { DateFormatting.localDay }
    }

    /// Books being read, the most recently opened first.
    var reading: [Book]
    var goal: Goal?
    var streak: Streak?
    var updatedAt: Date
    /// Today, this week and streak, as on the Stats page (nil in snapshots from older builds).
    var rings: [Ring]? = nil
    /// Books finished this year, oldest first.
    var finished: [Spine]? = nil
    /// The other shelves the bookshelf widget can show, and the books standing on them, each once
    /// (nil in snapshots from older builds). See WidgetShelves.
    var shelves: [Shelf]? = nil
    var shelfBooks: [Spine]? = nil
    var lastLog: LastLog? = nil
    /// The last seven days as of `streak.day`, oldest first (nil in snapshots from older builds).
    var days: [Day]? = nil

    static let empty = WidgetSnapshot(reading: [], goal: nil, streak: nil, updatedAt: .distantPast)

    func ring(_ key: String) -> Ring? { rings?.first { $0.key == key } }

    /// The week as it stands on `date`: days the snapshot hasn't seen yet count as nothing read,
    /// and a new week starts from zero on Monday. Nil when the snapshot has no daily totals.
    func week(on date: Date, calendar: Calendar = .current) -> Week? {
        guard let days else { return nil }
        let byDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        let today = calendar.startOfDay(for: date)
        let seven: [Day] = (0 ..< 7).map { i in
            let day = calendar.date(byAdding: .day, value: i - 6, to: today) ?? today
            let key = Streak.dayFormatter.string(from: day)
            return byDate[key] ?? Day(date: key, pages: 0, seconds: 0, percent: 0)
        }
        // Sunday is 1 in the Gregorian calendar; Monday starts the week.
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: today)
        let sinceMonday = seven.suffix((weekday + 5) % 7 + 1)
        return Week(
            days: seven,
            pages: sinceMonday.reduce(0) { $0 + $1.pages },
            seconds: sinceMonday.reduce(0) { $0 + $1.seconds },
            activeDays: sinceMonday.filter(\.isActive).count
        )
    }

    static func spineTitle(_ title: String) -> String {
        var short = title
        for separator in [": ", " (", " [", " - ", " – ", " — "] {
            if let cut = short.range(of: separator) { short = String(short[..<cut.lowerBound]) }
        }
        short = short.trimmingCharacters(in: .whitespacesAndNewlines)
        return short.isEmpty ? title.trimmingCharacters(in: .whitespacesAndNewlines) : short
    }

    /// The spine title, then shorter forms for spines too short for all of it, best first:
    /// 1. the whole title without a leading "The", "A" or "An" ("Butcher's Masquerade"), which
    ///    keeps every word that says which book it is;
    /// 2. the title cut back a word at a time, always at a whole word ("Tress of the Emerald",
    ///    "Tress"), never ending on a small word ("The Way of") or being one alone ("The");
    /// 3. last of all, cuts that end on a possessive ("The Butcher's"), which read as a title
    ///    cut mid-thought.
    static func spineTitles(_ title: String) -> [String] {
        let small: Set<String> = ["a", "an", "the", "of", "and", "in", "on", "to", "for", "at", "by", "with", "from", "or", "&"]
        let full = spineTitle(title)
        var words = full.split(separator: " ").map(String.init)
        var forms = [full]
        if words.count > 2, ["the", "a", "an"].contains(words[0].lowercased()) {
            forms.append(words.dropFirst().joined(separator: " "))
        }
        var lastResorts: [String] = []
        while words.count > 1 {
            words.removeLast()
            while words.count > 1, let last = words.last, small.contains(last.lowercased()) { words.removeLast() }
            if words.count == 1, small.contains(words[0].lowercased()) { break }
            let form = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",;:-–—"))
            if form.isEmpty || forms.contains(form) || lastResorts.contains(form) { continue }
            if endsOnPossessive(form) { lastResorts.append(form) } else { forms.append(form) }
        }
        return forms + lastResorts
    }

    /// "The Butcher's", "Carl's": a cut that ends on a possessive.
    static func endsOnPossessive(_ form: String) -> Bool {
        let lower = form.lowercased()
        return ["'s", "’s", "s'", "s’"].contains(where: lower.hasSuffix)
    }

    /// A title broken into two lines at the word that evens them out most ("Butcher's\nMasquerade"),
    /// for a spine wide enough to letter it twice. Nil for a single word.
    static func twoLines(_ form: String) -> String? { lines(form, 2)?.joined(separator: "\n") }

    /// The same for two lines or three; nil when there are fewer words than lines.
    static func lines(_ form: String, _ count: Int) -> [String]? {
        let words = form.split(separator: " ").map(String.init)
        guard count > 1, words.count >= count else { return count == 1 && !words.isEmpty ? [words.joined(separator: " ")] : nil }
        var best: (lines: [String], longest: Int)?
        for i in 1 ... words.count - count + 1 {
            guard let rest = lines(words[i...].joined(separator: " "), count - 1) else { continue }
            let all = [words[..<i].joined(separator: " ")] + rest
            let longest = all.map(\.count).max() ?? 0
            if best == nil || longest < best!.longest { best = (all, longest) }
        }
        return best?.lines
    }

    /// "12h", "3h 20m", "45m".
    static func duration(_ seconds: Int) -> String { DateFormatting.hours(seconds) }

    func book(id: UUID?) -> Book? {
        guard let id else { return reading.first }
        return reading.first { $0.id == id } ?? reading.first
    }
}

/// Links the widgets open. The app routes them in `DeepLinks`.
enum AuroraLink {
    static func book(_ bookId: UUID) -> URL { URL(string: "aurora://book/\(bookId.uuidString.lowercased())")! }
    static let stats = URL(string: "aurora://stats")!
    static let goals = URL(string: "aurora://goals")!
    static let home = URL(string: "aurora://home")!
    /// The Library tab (the Bookshelf widget).
    static let library = URL(string: "aurora://library")!
}
