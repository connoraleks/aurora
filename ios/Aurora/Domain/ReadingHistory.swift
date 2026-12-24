import Foundation

/// What `GET /api/v1/history` returns: one month of the reader's log, day by day. The website
/// works out what each entry counted, each day's shade and every line of words
/// (src/domain/history.ts), so the app and the website show the same month.
struct ReadingHistory: Decodable {
    /// YYYY-MM
    let month: String
    let today: String
    /// The month of the reader's first entry: there is nothing to page back to before it.
    let firstMonth: String
    /// "18 reading days", or "Nothing logged this month".
    let readingDays: String
    /// What those days added up to: "412 pages · 6h 20m listened". Empty when it is nothing.
    let summary: String
    /// Only the days with an entry or a streak fix, oldest first.
    var days: [Day]

    struct Day: Decodable, Identifiable {
        let date: String
        /// 0 to 4, the shades of the year of squares on Stats.
        let level: Int
        /// Marked as read after the fact, to keep a streak: nothing was logged for it.
        let fixed: Bool
        /// "64 pages · 1h 5m listened", "Nothing new counted" or "Marked as read to keep your streak".
        let summary: String
        /// The book read most recently that day first.
        var books: [Book]
        var id: String { date }
    }

    struct Book: Decodable, Identifiable {
        let userBookId: UUID
        let bookId: UUID
        let title: String
        /// The cover this reader sees for the book (the server's cover_for).
        let coverUrl: String?
        /// "42 pages · 35m read", or empty when the day's entries counted nothing new.
        let summary: String
        /// Newest first.
        var entries: [Entry]
        var id: UUID { userBookId }
        var coverURL: URL? { coverUrl.flatMap { URL(string: $0) } }
    }

    /// A log entry as a book's reading log has it, and the page of the entry before it in the
    /// same book (for "+22 pages").
    struct Entry: Decodable, Identifiable {
        let event: ProgressEvent
        let previousPage: Int?
        var id: Int { event.id }

        private enum CodingKeys: String, CodingKey { case previousPage = "previous_page" }

        init(from decoder: Decoder) throws {
            event = try ProgressEvent(from: decoder)
            previousPage = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Int.self, forKey: .previousPage)
        }
    }

    func day(_ date: String) -> Day? { days.first { $0.date == date } }

    /// The month without one entry, shown the moment it is deleted; the fresh month follows
    /// from the server with what the rest then count.
    func removing(entry id: Int) -> ReadingHistory {
        var copy = self
        copy.days = days.map { day in
            var day = day
            day.books = day.books.compactMap { book in
                var book = book
                book.entries.removeAll { $0.id == id }
                return book.entries.isEmpty ? nil : book
            }
            return day
        }
        return copy
    }
}

/// The calendar a month of history is laid out on: Monday first, like the year of squares on
/// Stats. The same rules as src/domain/history.ts (monthGrid, addMonths, dayToShow), so a
/// month has the same shape and opens on the same day as on the website.
enum HistoryCalendar {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func date(_ day: String) -> Date? { DateFormatting.day.date(from: String(day.prefix(10))) }
    private static func string(_ date: Date) -> String { DateFormatting.day.string(from: date) }

    private static func formatted(_ day: String, _ format: String) -> String {
        guard let date = date(day) else { return day }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f.string(from: date)
    }

    /// The month of a day: "2026-12" for "2026-12-24".
    static func month(of day: String) -> String { String(day.prefix(7)) }

    /// The month before or after (YYYY-MM).
    static func add(months: Int, to month: String) -> String {
        guard let first = date("\(month)-01"), let moved = utc.date(byAdding: .month, value: months, to: first) else { return month }
        return String(string(moved).prefix(7))
    }

    /// The last day of a month (YYYY-MM-DD).
    static func lastDay(of month: String) -> String {
        guard let next = date("\(add(months: 1, to: month))-01"), let last = utc.date(byAdding: .day, value: -1, to: next) else { return "\(month)-28" }
        return string(last)
    }

    /// A month as weeks of seven days, Monday first, with nil before the 1st and after the last day.
    static func weeks(of month: String) -> [[String?]] {
        guard let first = date("\(month)-01"), let count = utc.range(of: .day, in: .month, for: first)?.count else { return [] }
        // Calendar counts Sunday as 1; Monday first makes Monday 0.
        let lead = (utc.component(.weekday, from: first) + 5) % 7
        var cells: [String?] = Array(repeating: nil, count: lead)
        for offset in 0 ..< count {
            cells.append(utc.date(byAdding: .day, value: offset, to: first).map(string))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0 ..< $0 + 7]) }
    }

    /// The day a month opens on: the day asked for when it is in the month and not after
    /// today, else today in this month, else the last day of the month with anything on it,
    /// else its 1st.
    static func dayToShow(month: String, today: String, lastDayWithReading: String?, asked: String? = nil) -> String {
        if let asked, asked.count == 10, asked >= "\(month)-01", asked <= lastDay(of: month), asked <= today { return asked }
        if self.month(of: today) == month { return today }
        return lastDayWithReading ?? "\(month)-01"
    }

    /// "December 2026"
    static func monthTitle(_ month: String) -> String { formatted("\(month)-01", "MMMM yyyy") }

    /// "Thursday, December 3", with the year when it isn't this one.
    static func dayTitle(_ day: String, today: String) -> String {
        formatted(day, day.prefix(4) == today.prefix(4) ? "EEEE, MMMM d" : "EEEE, MMMM d, yyyy")
    }

    /// "3", the number on a day's square.
    static func dayNumber(_ day: String) -> String { String(Int(day.suffix(2)) ?? 0) }
}
