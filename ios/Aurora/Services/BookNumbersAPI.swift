import Foundation

/// A reader's books in numbers, pushed on any stack: yours with no reader, else those of
/// somebody whose library you can see. The website's /stats/numbers and /people/<name>/numbers.
struct NumbersRoute: Hashable, Codable {
    struct Reader: Hashable, Codable {
        let id: UUID
        /// For the page's name and words: "Priya's books in numbers".
        let firstName: String
    }

    var reader: Reader? = nil
    /// "all" or a year. Nil: the website's pick, this year when something was finished in it.
    var scope: String? = nil
}

/// The books behind one number of that page (the website's …/numbers/books?in=genre&is=fantasy).
struct NumbersBooksRoute: Hashable, Codable {
    /// Whose numbers, and the year they were showing.
    let numbers: NumbersRoute
    let chart: BookNumbers.Chart
    /// Which one within the chart: a genre's slug, an author's name key, "2010", "under-200".
    var key = ""
}

/// A year, or all time.
struct NumbersScope: Decodable, Hashable {
    let kind: String
    let year: Int?

    var isAll: Bool { year == nil }
    /// How a link names it: "all", "2026" (scopeParam).
    var param: String { year.map { String($0) } ?? "all" }
    /// "2026" or "All time" (scopeLabel).
    var label: String { year.map { String($0) } ?? "All time" }
}

/// One number and the books behind it (NumbersGroup in src/domain/book-numbers.ts).
struct NumbersGroup: Decodable, Identifiable, Hashable {
    let key: String
    let label: String
    let books: Int
    let rated: Int
    /// In stars, to one decimal.
    let average: Double?
    /// 0 to 1: its size against the biggest of its chart.
    let bar: Double
    /// The books behind it, best rated first.
    let ids: [String]
    /// What the page of those books is called, and says under it.
    let heading: String
    let line: String

    var id: String { key }
}

/// A book named as an answer: "Frankenstein, 1818".
struct NumbersFact: Decodable, Hashable {
    let id: String
    let title: String
    let detail: String

    var bookId: UUID? { UUID(uuidString: id) }
}

/// A finished book, as the lists of the page show it.
struct NumbersBook: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let authors: [String]
    let coverUrl: String?
    /// 1 to 10 (half stars).
    let rating: Double?
    /// YYYY-MM-DD, or nil: no day was given, or its reader keeps their dates to themselves.
    let finishedOn: String?

    var bookId: UUID? { UUID(uuidString: id) }
    var coverURL: URL? { coverUrl.flatMap { URL(string: $0) } }
    var stars: Int? { rating.map { Int($0.rounded()) } }
}

/// Everything the page shows (BookNumbers in src/domain/book-numbers.ts). The website counts;
/// the app draws the answer and has no counting rule of its own.
struct BookNumbers: Decodable {
    /// Which chart a number is in (NUMBERS_CHARTS).
    enum Chart: String, Hashable, Codable { case all, rating, genre, author, decade, length, format }

    struct Ratings: Decodable {
        /// Ten bars, half a star to five.
        let bars: [NumbersGroup]
        let rated: Int
        let most: NumbersGroup?
        let five: NumbersGroup
        let unrated: NumbersGroup
    }

    struct Genres: Decodable {
        let most: [NumbersGroup]
        let best: [NumbersGroup]
        let none: NumbersGroup?
    }

    struct Authors: Decodable {
        let most: [NumbersGroup]
        let best: [NumbersGroup]
        /// How many different authors, also beyond the list.
        let count: Int
        /// A year only: authors with nothing finished before it. `books` counts the authors.
        let fresh: NumbersGroup?
    }

    struct Decades: Decodable {
        let bars: [NumbersGroup]
        let best: NumbersGroup?
        let oldest: NumbersFact?
        let newest: NumbersFact?
    }

    struct Length: Decodable {
        let bars: [NumbersGroup]
        let averagePages: Int?
        let longest: NumbersFact?
        let formats: [NumbersGroup]
    }

    let scope: NumbersScope
    /// Years with a finished book, newest first. Empty when the dates are kept private.
    let years: [Int]
    let all: NumbersGroup
    let pages: Int
    let seconds: Int
    let ratings: Ratings
    let genres: Genres
    let authors: Authors
    let decades: Decades
    let length: Length
    /// Every book a group names, by id.
    let library: [String: NumbersBook]

    /// The group a tap opened, or nil when nothing fits any more (numbersGroup).
    func group(_ chart: Chart, _ key: String) -> NumbersGroup? {
        func find(_ groups: [NumbersGroup], _ more: NumbersGroup?...) -> NumbersGroup? {
            (groups + more.compactMap { $0 }).first { $0.key == key }
        }
        switch chart {
        case .all: return all
        case .rating: return find(ratings.bars, ratings.unrated)
        case .genre: return find(genres.most, genres.none)
        case .author: return find(authors.most + authors.best, authors.fresh)
        case .decade: return find(decades.bars)
        case .length: return find(length.bars)
        case .format: return find(length.formats)
        }
    }
}

/// The few lines a card or a profile shows before the page is opened.
struct NumbersTeaser: Decodable, Hashable {
    struct Genre: Decodable, Hashable, Identifiable {
        let slug: String
        let label: String
        let books: Int
        var id: String { slug }
    }

    struct Author: Decodable, Hashable {
        let name: String
        let books: Int
    }

    let scope: NumbersScope
    let books: Int
    /// Up to three, most read first.
    let genres: [Genre]
    let author: Author?
    let average: Double?
}

/// The orders a list of books can take (BOOK_ORDERS).
enum NumbersOrder: String, CaseIterable, Identifiable {
    case rating, finished, title

    var id: String { rawValue }
    var label: String {
        switch self {
        case .rating: "Highest rated"
        case .finished: "Latest finish"
        case .title: "Title"
        }
    }
}

/// What `GET /api/v1/numbers` answers.
struct ReaderNumbers: Decodable {
    /// Every book of the answer by id, in the orders besides best rated (bookOrders).
    struct Orders: Decodable {
        let finished: [String]
        let title: [String]
    }

    let numbers: BookNumbers
    let teaser: NumbersTeaser?
    /// False for a reader who keeps their reading days to themselves: all time is all there is.
    let datesShown: Bool
    let orders: Orders

    /// A group's books in the order asked for. Best rated first is the group's own order; the
    /// others follow the website's lists, so no ordering rule is written here.
    func books(of group: NumbersGroup, by order: NumbersOrder) -> [NumbersBook] {
        let books = group.ids.compactMap { numbers.library[$0] }
        guard order != .rating else { return books }
        let list = order == .finished ? orders.finished : orders.title
        let place = Dictionary(list.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return books.enumerated()
            .sorted { a, b in
                let (x, y) = (place[a.element.id] ?? .max, place[b.element.id] ?? .max)
                return x == y ? a.offset < b.offset : x < y
            }
            .map(\.element)
    }
}

/// `GET /api/v1/numbers?part=teaser`: only the few lines.
struct NumbersCard: Decodable {
    let teaser: NumbersTeaser?
    let datesShown: Bool
}

/// The words of the page that depend on whose numbers they are, the same as the website's
/// (src/components/book-numbers.tsx).
struct NumbersWords: Hashable {
    /// Nil: they are yours.
    let name: String?

    init(_ route: NumbersRoute) { name = route.reader?.firstName }
    init(name: String?) { self.name = name }

    var mine: Bool { name == nil }
    /// "Your books in numbers", "Priya's books in numbers".
    var title: String { "\(name.map(Words.possessive) ?? "Your") books in numbers" }
    var readsMost: String { mine ? "You read most" : "Reads most" }
    var givesMost: String { mine ? "You give most often" : "Gives most often" }
    var ratedHighest: String { mine ? "You rated highest" : "Rated highest" }
    var howRead: String { mine ? "How you read them" : "How they were read" }
    var authorsRead: String { mine ? "Authors you read" : "Authors read" }
    var newAuthors: String { mine ? "New to you this year" : "New this year" }
    var nothingRated: String { mine ? "Rate a book you finished and your ratings line up here." : "Nothing rated yet." }
    var nothingFinished: String {
        name.map { "\($0) hasn't finished a book here yet." } ?? "Finish a book and it is counted here: by rating, genre, author, decade and length."
    }

    /// "4.1": an average in stars, to one decimal.
    static func average(_ stars: Double) -> String { String(format: "%.1f", stars) }
}

extension AuroraAPI {
    /// A reader's books in numbers: yours with no reader. Somebody else's are answered only when
    /// you can see their library.
    func bookNumbers(reader: UUID?, scope: String?) async throws -> ReaderNumbers {
        try JSONDecoder().decode(ReaderNumbers.self, from: await webRequest("api/v1/numbers", query: numbersQuery(reader: reader, scope: scope)))
    }

    /// The few lines for a card on Stats or a profile.
    func numbersCard(reader: UUID?) async throws -> NumbersCard {
        let query = numbersQuery(reader: reader, scope: nil) + [URLQueryItem(name: "part", value: "teaser")]
        return try JSONDecoder().decode(NumbersCard.self, from: await webRequest("api/v1/numbers", query: query))
    }

    private func numbersQuery(reader: UUID?, scope: String?) -> [URLQueryItem] {
        // The reader's own time zone decides which year "this year" is.
        var query = [URLQueryItem(name: "tz", value: TimeZone.current.identifier)]
        if let reader { query.append(URLQueryItem(name: "reader", value: reader.uuidString.lowercased())) }
        if let scope { query.append(URLQueryItem(name: "scope", value: scope)) }
        return query
    }
}
