import Foundation

/// A series as Search lists it (/api/v1/series/search).
struct SeriesSummary: Codable, Hashable {
    /// One of its first books, for the stack of covers.
    struct Cover: Codable, Hashable {
        let title: String
        let authors: [String]
        let coverUrl: String?
    }

    /// SeriesShelf.key of its name.
    let key: String
    let name: String
    let author: String?
    /// How many books it has, as far as anyone knows.
    var count: Int
    var books: [Cover]
}

/// One of those with how many of its books are in your library.
struct SeriesMatch: Hashable, Identifiable {
    var series: SeriesSummary
    var inLibrary = 0

    var id: String { series.key + "|" + SearchMatch.authorKey(series.author ?? "") }

    /// "Frank Herbert · 6 books · 1 in your library" (seriesLine on the website).
    var facts: String {
        var parts: [String] = []
        if let author = series.author, !author.isEmpty { parts.append(author) }
        parts.append(Words.counted(series.count, "book"))
        if inLibrary > 0 { parts.append("\(inLibrary) in your library") }
        return parts.joined(separator: " · ")
    }

    var route: SeriesRoute { SeriesRoute(name: series.name, author: series.author) }
}

/// Opens a series' page. Its author rides along, for a name two authors use.
struct SeriesRoute: Hashable, Codable {
    let name: String
    var author: String?
}

/// Series in Search: the ones among your own books, and those with the catalog's. The website
/// gathers a series' books from what the catalogs say about each (src/domain/series-search.ts);
/// the tests on both sides check the same cases for what's here.
enum SeriesSearch {
    /// The covers in a series' stack.
    static let covers = 3

    /// The same series: one name, and one author where both say who.
    private static func isSame(_ a: SeriesSummary, _ b: SeriesSummary) -> Bool {
        guard a.key == b.key else { return false }
        guard let one = a.author, let other = b.author, !one.isEmpty, !other.isEmpty else { return true }
        return SearchMatch.authorKey(one) == SearchMatch.authorKey(other)
    }

    /// Series that fit what was typed, best fit first, in the order given when they fit as well.
    /// A "series" of one book is left out: it's a book.
    static func rank(_ query: String, _ list: [SeriesMatch], limit: Int = 8) -> [SeriesMatch] {
        // An exact name, then names, then authors: 3, 2 and 1.
        SearchMatch.best(list.filter { $0.series.count > 1 }, limit: limit) { match in
            let fit = SearchMatch.score(query, title: match.series.name, others: [match.series.author])
            return fit == 4 ? 3 : fit >= 2 ? 2 : fit
        }
    }

    /// The series among your own books that fit what you typed, best fit first, then the latest touched.
    static func library(_ query: String, in shelf: [ShelfEntry], limit: Int = 12) -> [SeriesMatch] {
        var order: [String] = []
        var found: [String: (name: String, count: Int, entries: [(entry: ShelfEntry, position: Double?)])] = [:]
        for entry in shelf {
            guard let series = SeriesShelf.placement(entry.bookcaseSeries) else { continue }
            if found[series.key] == nil {
                order.append(series.key)
                found[series.key] = (series.name, 0, [])
            }
            found[series.key]?.count = max(found[series.key]?.count ?? 0, series.count ?? 0, Int(series.position ?? 0))
            found[series.key]?.entries.append((entry, series.position))
        }
        let all: [SeriesMatch] = order.compactMap { key in
            guard let s = found[key] else { return nil }
            let inOrder = s.entries.enumerated().sorted { a, b in
                let places = (a.element.position ?? .infinity, b.element.position ?? .infinity)
                return places.0 == places.1 ? a.offset < b.offset : places.0 < places.1
            }.map(\.element.entry)
            let books = inOrder.prefix(covers).map { SeriesSummary.Cover(title: $0.book.title, authors: $0.book.authors, coverUrl: $0.coverUrl) }
            let summary = SeriesSummary(key: key, name: s.name, author: inOrder.first?.book.authors.first, count: max(s.count, s.entries.count), books: books)
            return SeriesMatch(series: summary, inLibrary: s.entries.count)
        }
        return rank(query, all, limit: limit)
    }

    /// Yours first, then the catalog's that aren't already there. The catalog fills in how many
    /// books yours has, and covers for its stack.
    static func merge(_ mine: [SeriesMatch], _ catalog: [SeriesSummary], limit: Int) -> [SeriesMatch] {
        var left = catalog
        let yours = mine.map { match in
            guard let at = left.firstIndex(where: { isSame($0, match.series) }) else { return match }
            let known = left.remove(at: at)
            var full = match
            full.series.count = max(match.series.count, known.count)
            if known.books.count > match.series.books.count { full.series.books = known.books }
            return full
        }
        return Array((yours + left.map { SeriesMatch(series: $0) }).prefix(limit))
    }
}

/// A series' page: its books in reading order, yours marked (seriesSpace on the website).
struct SeriesSpace: Equatable {
    /// More than this at once, and the page asks first.
    static let addRestAsks = 10
    /// The most one press adds.
    static let addRestMost = 60

    private(set) var tiles: [AuthorTile] = []

    /// How many of them are in your library.
    var mine: Int { tiles.filter { $0.status != nil }.count }
    /// The ones you could add, in order.
    var missing: [AuthorTile] { tiles.filter { $0.status == nil && $0.candidate != nil } }

    init() {}

    /// The page's books from your shelf and the catalog's (`found`, most read first). Your copy
    /// counts when your library files it in this series, or when it's one of the series' books by title.
    init(name: String, author: String?, shelf: [ShelfEntry], found: [BookCandidate]) {
        let key = SeriesShelf.key(name)
        let by = author.map(SearchMatch.authorKey) ?? ""
        let foundKeys = found.map { SearchMatch.bookKey(title: $0.title, author: $0.authors.first) }
        let mine: [ShelfEntry] = shelf.compactMap { entry in
            let series = SeriesShelf.placement(entry.bookcaseSeries)
            let inName = series?.key == key
            let own = SearchMatch.bookKey(title: entry.book.title, author: entry.book.authors.first)
            let listed = found.indices.first { found[$0].bookId == entry.book.id || foundKeys[$0] == own }
            let position = inName ? series?.position : nil
            // "Not in a series" is your own word on it.
            if entry.seriesName == "" { return nil }
            if listed == nil {
                guard inName else { return nil }
                // Another author's copy stays when its place is free: a series can change hands.
                let theirs = by.isEmpty || entry.book.authors.contains { SearchMatch.authorKey($0) == by }
                if !theirs, let position, found.contains(where: { $0.seriesPosition == position }) { return nil }
            }
            var copy = entry
            copy.titleSeries = nil
            copy.seriesName = name
            copy.seriesPosition = position ?? listed.flatMap { found[$0].seriesPosition }
            return copy
        }
        let theirs = found.map { book in
            var book = book
            book.seriesName = name
            return book
        }
        let space = AuthorSpace(mine: mine, catalog: theirs, finished: [:])
        tiles = space.series.flatMap(\.tiles) + space.standalone
    }

    /// "6 books · 2 in your library", under the series' name.
    static func countLine(of books: Int, mine: Int) -> String {
        mine > 0 ? "\(Words.counted(books, "book")) · \(mine) in your library" : Words.counted(books, "book")
    }

    /// "Add the other 4 books", or nil when there's none to add.
    static func addRestLabel(mine: Int, missing: Int) -> String? {
        guard missing > 0 else { return nil }
        if mine == 0 { return missing == 1 ? "Add the book" : "Add all \(missing) books" }
        return missing == 1 ? "Add the other book" : "Add the other \(missing) books"
    }
}

extension AuthorTile {
    /// "2. Dune Messiah": a book on its series' page. One without a number is just its title.
    var numberedTitle: String { position.map { "\(seriesNumber($0)). \(title)" } ?? title }
}
