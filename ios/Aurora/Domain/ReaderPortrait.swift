import Foundation

/// Reader portrait: a card the app writes about a reader from what they already logged. The
/// database adds up the numbers for whoever may see them (public.reader_portrait); this turns
/// them into a headline ("Night-owl fantasy reader") and a few lines, for the panel on a
/// profile. The share picture is drawn by the website with the same words. No setup: it
/// appears once three books are finished, and each line only when there's enough behind it to
/// say something true. Mirrors src/domain/reader-portrait.ts, line for line.
struct ReaderPortrait: Decodable, Equatable {
    typealias Format = ReadingFormat

    enum DayPart: String, CaseIterable {
        case morning, afternoon, evening, night

        var headline: String {
            switch self {
            case .morning: "Early-bird"
            case .afternoon: "Afternoon"
            case .evening: "Evening"
            case .night: "Night-owl"
            }
        }

        var when: String {
            switch self {
            case .morning: "Mostly in the morning"
            case .afternoon: "Mostly in the afternoon"
            case .evening: "Mostly in the evening"
            case .night: "Mostly late at night"
            }
        }
    }

    struct GenreCount: Equatable {
        let slug: String
        let books: Int
    }

    struct Length: Equatable {
        let medianPages: Int
        let books: Int
    }

    struct Series: Equatable {
        var started = 0
        var continued = 0
        var completed = 0
        var books = 0
    }

    struct Pace: Equatable {
        let medianDays: Int?
        let datedBooks: Int
        let lastYear: Int
    }

    struct Hours: Equatable {
        var morning = 0
        var afternoon = 0
        var evening = 0
        var night = 0
        var days = 0
        var weekendDays = 0

        func count(_ part: DayPart) -> Int {
            switch part {
            case .morning: morning
            case .afternoon: afternoon
            case .evening: evening
            case .night: night
            }
        }
    }

    /// Finished books it takes before a portrait says anything.
    static let minBooks = 3

    /// Finished books (single comic issues aside).
    var books = 0
    /// Up to three genres, most read first.
    var genres: [GenreCount] = []
    /// Finished books whose genre is known.
    var genreBooks = 0
    /// Finished books by the format they're marked with.
    var formats: [Format: Int] = [:]
    /// The same in thousandths of a book, where a book followed with its audiobook (Listening) is
    /// half ebook, half audiobook for that part. Nil from a database that doesn't send it yet.
    var formatParts: [Format: Int]?
    var length: Length?
    var series = Series()
    /// Nil when the reader keeps their reading dates to themselves.
    var pace: Pace?
    /// Days with reading logged in each part of the day, over the last year. Nil like pace.
    var hours: Hours?
    /// The owner's own view: others don't get pace and time of day.
    var datesHidden = false

    init() {}

    // MARK: Reading what the database sent

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    /// A whole number of zero or more from whatever was sent; anything else is zero.
    private static func count(_ box: KeyedDecodingContainer<Key>?, _ name: String) -> Int {
        guard let box, let value = try? box.decodeIfPresent(Double.self, forKey: Key(name)), value.isFinite, value > 0 else { return 0 }
        return Int(value.rounded(.down))
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func nested(_ name: String) -> KeyedDecodingContainer<Key>? { try? c.nestedContainer(keyedBy: Key.self, forKey: Key(name)) }
        books = Self.count(c, "books")
        genreBooks = Self.count(c, "genre_books")
        if var list = try? c.nestedUnkeyedContainer(forKey: Key("genres")) {
            // Bounded, so a list that can't be stepped through can't hold the page up.
            var steps = 0
            while !list.isAtEnd, steps < 12 {
                steps += 1
                guard let g = try? list.nestedContainer(keyedBy: Key.self) else {
                    _ = try? list.decode(AnyValue.self)
                    continue
                }
                let slug = (try? g.decode(String.self, forKey: Key("slug"))) ?? ""
                let n = Self.count(g, "books")
                if Genres.known(slug), n > 0, genres.count < 3 { genres.append(GenreCount(slug: slug, books: n)) }
            }
        }
        func byFormat(_ box: KeyedDecodingContainer<Key>?) -> [Format: Int] {
            Dictionary(uniqueKeysWithValues: Format.allCases.map { ($0, Self.count(box, $0.rawValue)) })
        }
        formats = byFormat(nested("formats"))
        formatParts = nested("format_parts").map { byFormat($0) }
        if let l = nested("length"), Self.count(l, "median_pages") > 0 {
            length = Length(medianPages: Self.count(l, "median_pages"), books: Self.count(l, "books"))
        }
        let s = nested("series")
        series = Series(started: Self.count(s, "started"), continued: Self.count(s, "continued"), completed: Self.count(s, "completed"), books: Self.count(s, "books"))
        if let p = nested("pace") {
            let days = Self.count(p, "median_days")
            pace = Pace(medianDays: days > 0 ? days : nil, datedBooks: Self.count(p, "dated_books"), lastYear: Self.count(p, "last_year"))
        }
        if let h = nested("hours") {
            hours = Hours(morning: Self.count(h, "morning"), afternoon: Self.count(h, "afternoon"), evening: Self.count(h, "evening"),
                          night: Self.count(h, "night"), days: Self.count(h, "days"), weekendDays: Self.count(h, "weekend_days"))
        }
        datesHidden = (try? c.decodeIfPresent(Bool.self, forKey: Key("dates_hidden"))) == true
    }

    /// Steps past one value of any shape in a list.
    private struct AnyValue: Decodable {
        init(from decoder: Decoder) throws {}
    }

    // MARK: The parts

    /// True once there's enough finished to draw a portrait.
    var isReady: Bool { books >= Self.minBooks }

    /// The genre a reader leans to: their most read, when it's at least two books and three in ten.
    var leadingGenre: String? {
        guard let top = genres.first, top.books >= 2, top.books * 10 >= genreBooks * 3 else { return nil }
        return top.slug
    }

    /// The part of the day most of their reading falls in: four in ten or more, from at least five.
    var leadingDayPart: DayPart? {
        guard let hours else { return nil }
        let total = DayPart.allCases.reduce(0) { $0 + hours.count($1) }
        guard total >= 5 else { return nil }
        // The first of equals wins, in the day's order.
        var top = DayPart.morning
        for part in DayPart.allCases where hours.count(part) > hours.count(top) { top = part }
        return hours.count(top) * 10 >= total * 4 ? top : nil
    }

    struct FormatShare: Equatable, Identifiable {
        let format: Format
        /// Whole percent, rounded down like every percent in the app.
        let percent: Int
        var id: String { format.rawValue }
        var label: String { format.label }
    }

    /// How they read, biggest share first; formats they never used are left out. Empty under three books.
    var formatShares: [FormatShare] {
        let read = formatParts ?? formats
        let oneBook = formatParts == nil ? 1 : 1000
        let counts = Format.allCases.map { (format: $0, books: read[$0] ?? 0) }
        let total = counts.reduce(0) { $0 + $1.books }
        guard total >= Self.minBooks * oneBook else { return [] }
        return counts.enumerated()
            .filter { $0.element.books > 0 }
            // Biggest first; equals keep paper, ebook, audiobook order.
            .sorted { $0.element.books != $1.element.books ? $0.element.books > $1.element.books : $0.offset < $1.offset }
            .map { FormatShare(format: $0.element.format, percent: $0.element.books * 100 / total) }
    }

    /// "Night-owl fantasy reader", "Fantasy reader", "Night-owl reader" or "Wide-ranging reader".
    var headline: String {
        let part = leadingDayPart
        let label = leadingGenre.map(Genres.label)
        if let part, let label { return "\(part.headline) \(label.lowercased()) reader" }
        if let label { return "\(label) reader" }
        if let part { return "\(part.headline) reader" }
        return "Wide-ranging reader"
    }

    enum FactKey: String {
        case genres, formats, when, pace, length, series
    }

    struct Fact: Equatable, Identifiable {
        let key: FactKey
        let label: String
        let value: String
        var id: String { key.rawValue }
    }

    /// "1,234"
    private static func formatCount(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    private static func books(_ n: Int) -> String { "\(formatCount(n)) \(n == 1 ? "book" : "books")" }

    private var genresValue: String? {
        genres.isEmpty ? nil : genres.map { Genres.label($0.slug) }.joined(separator: ", ")
    }

    private var formatsValue: String? {
        let shares = formatShares
        return shares.isEmpty ? nil : shares.map { "\($0.label) \($0.percent)%" }.joined(separator: " · ")
    }

    private var whenValue: String? {
        guard let hours else { return nil }
        // Two days in seven are weekend days; half or more of the reading days is a lean.
        let weekends = hours.days >= 7 && hours.weekendDays * 2 >= hours.days
        if let part = leadingDayPart { return weekends ? "\(part.when), weekends most of all" : part.when }
        if weekends { return "Weekends most of all" }
        return hours.days >= 5 ? "At all hours" : nil
    }

    private var paceValue: String? {
        guard let pace else { return nil }
        var parts: [String] = []
        if let days = pace.medianDays, pace.datedBooks >= Self.minBooks {
            parts.append(days == 1 ? "A book in a day" : "About \(Self.formatCount(days)) days a book")
        }
        if pace.lastYear > 0 { parts.append("\(Self.books(pace.lastYear)) in the last year") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// A typical book's pages to the nearest ten (half rounds up, as on the website), nil with too few to say.
    private var typicalPages: Int? {
        guard let length, length.books >= Self.minBooks else { return nil }
        return max(10, Int((Double(length.medianPages) / 10 + 0.5).rounded(.down)) * 10)
    }

    private var lengthValue: String? {
        guard let pages = typicalPages else { return nil }
        if pages < 250 { return "Quick reads, around \(Self.formatCount(pages)) pages" }
        if pages >= 450 { return "Long reads, around \(Self.formatCount(pages)) pages" }
        return "Around \(Self.formatCount(pages)) pages a book"
    }

    private var seriesValue: String? {
        let s = series
        if s.completed > 0 { return "Series finisher: \(Self.formatCount(s.completed)) read start to finish" }
        if s.started >= 2, s.continued * 2 >= s.started {
            return "Sticks with a series: past book one in \(Self.formatCount(s.continued)) of \(Self.formatCount(s.started))"
        }
        if s.started >= 3 { return "Series sampler: \(Self.formatCount(s.started)) started" }
        if books >= 5, s.books * 4 < books { return "Mostly standalones" }
        return nil
    }

    /// The portrait's lines, in the order they're shown. A line with nothing behind it is left out.
    var facts: [Fact] {
        let lines: [(FactKey, String, String?)] = [
            (.genres, "Top genres", genresValue),
            (.formats, "Format", formatsValue),
            (.when, "When", whenValue),
            (.pace, "Pace", paceValue),
            (.length, "Length", lengthValue),
            (.series, "Series", seriesValue),
        ]
        return lines.compactMap { key, label, value in value.map { Fact(key: key, label: label, value: $0) } }
    }

    /// The numbers the panel sets big: books in the last year, pages a book, days a book, series finished.
    var numbers: [BigNumber] {
        var out: [BigNumber] = []
        if let pace, pace.lastYear > 0 { out.append(BigNumber(value: pace.lastYear, label: "in the last year")) }
        if let pages = typicalPages { out.append(BigNumber(value: pages, label: "pages a book")) }
        if let pace, let days = pace.medianDays, pace.datedBooks >= Self.minBooks {
            out.append(BigNumber(value: days, label: days == 1 ? "day a book" : "days a book"))
        }
        if series.completed > 0 { out.append(BigNumber(value: series.completed, label: "series finished")) }
        return out
    }

    /// The panel's lines under its ring and numbers: the facts those don't already say.
    var lines: [Fact] {
        let said: Set<FactKey> = [.formats, .pace, .length]
        return facts.filter { !said.contains($0.key) && !($0.key == .series && series.completed > 0) }
    }

    /// Under the portrait on the owner's own page, when they hide their reading dates.
    static let datesHiddenNote = "Only you see your pace and when you read, because you hide your reading dates."
    /// On the owner's own page before there's a portrait.
    static let emptyNote = "Finish three books and the app writes your reader portrait here."
    /// Under the portrait, so it's clear nobody typed this.
    static let caption = "Written by the app from the reading log."
}
