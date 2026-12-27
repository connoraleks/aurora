import Foundation

/// An author's page as "your place in their books": each series in order with your books ticked
/// off, the book to read next, and the ones that stand alone. Worked out from your own shelf and
/// the author's books from the catalog (`AuroraAPI.authorPage`), so your half shows at once and a
/// book you add moves by itself. Mirrors src/domain/author-page.ts; tests on both sides use the
/// same cases.
struct AuthorSpace: Equatable {
    struct Series: Equatable, Identifiable {
        let key: String
        let name: String
        let read: Int
        let total: Int
        let tiles: [AuthorTile]
        var id: String { key }

        /// The cover a long series opens on: the one before the first you haven't read, so your
        /// place is in view (placeInSeries on the website).
        var place: Int {
            guard read > 0 else { return 0 }
            let next = tiles.firstIndex { $0.status != "finished" } ?? tiles.count
            return max(0, next - 1)
        }
    }

    struct UpNext: Equatable {
        let tile: AuthorTile
        let series: String

        /// "The Dark Tower, book 5"
        var line: String { tile.position.map { "\(series), book \(seriesNumber($0))" } ?? series }
    }

    struct Numbers: Equatable {
        var read = 0
        var pages = 0
        /// Your average in stars, to one decimal; nil before you've rated one.
        var average: Double?

        /// What the header shows. A zero is left out.
        var shown: [BigNumber] {
            var list: [BigNumber] = []
            if read > 0 { list.append(BigNumber(value: read, label: read == 1 ? "book read" : "books read")) }
            if pages > 0 { list.append(BigNumber(value: pages, label: "pages")) }
            if let average { list.append(BigNumber(value: 0, label: "your average", stars: average)) }
            return list
        }
    }

    private(set) var series: [Series] = []
    private(set) var standalone: [AuthorTile] = []
    private(set) var upNext: UpNext?
    private(set) var numbers = Numbers()
    /// Covers for the band behind the name; empty when there are too few for a row.
    private(set) var banner: [AuthorTile] = []

    init() {}

    private struct Place {
        let key: String
        let name: String
        let position: Double?
        let count: Int?
        let confirmed: Bool

        init(_ placement: SeriesPlacement) {
            key = placement.key
            name = placement.name
            position = placement.position
            count = placement.count
            confirmed = placement.confirmed
        }

        /// The series the catalog has a book in.
        init?(_ book: BookCandidate) {
            guard let name = book.seriesName else { return nil }
            let key = SeriesShelf.key(name)
            guard !key.isEmpty else { return nil }
            self.key = key
            self.name = name
            position = book.seriesPosition
            count = nil
            confirmed = true
        }
    }

    private struct Group {
        var name: String
        var confirmed: Bool
        var count: Int
        var tiles: [AuthorTile]
    }

    /// `mine` is your books by the author (SearchMatch.books), latest touched first, `catalog`
    /// theirs, most read first, and `finished` is `readInSeries` of your whole shelf.
    init(mine: [ShelfEntry], catalog: [BookCandidate], finished: [String: Int]) {
        let myKeys = mine.map { SearchMatch.bookKey(title: $0.book.title, author: nil) }
        let theirKeys = catalog.map { SearchMatch.bookKey(title: $0.title, author: nil) }
        var order: [String] = []
        var groups: [String: Group] = [:]
        var loose: [AuthorTile] = []

        func place(_ tile: AuthorTile, in series: Place?) {
            guard let series else { loose.append(tile); return }
            var group = groups[series.key] ?? Group(name: series.name, confirmed: series.confirmed, count: 0, tiles: [])
            if groups[series.key] == nil { order.append(series.key) }
            // Your books come first, so the name is the one your Library uses.
            if series.confirmed && !group.confirmed {
                group.name = series.name
                group.confirmed = true
            }
            group.count = max(group.count, series.count ?? 0)
            group.tiles.append(tile)
            groups[series.key] = group
        }

        for (index, entry) in mine.enumerated() {
            let at = catalog.indices.first { catalog[$0].bookId == entry.book.id || theirKeys[$0] == myKeys[index] }
            // Your own fix ("not in a series" too) wins; the catalog fills in what your copy doesn't say.
            var series = SeriesShelf.placement(entry.bookcaseSeries).map { Place($0) }
            if series == nil, entry.seriesName == nil, let at { series = Place(catalog[at]) }
            place(AuthorTile(entry, position: series?.position, rank: at, year: at.flatMap { catalog[$0].publishedYear }), in: series)
        }
        let mineByKey = Set(myKeys)
        let mineById = Set(mine.map(\.book.id))
        for (rank, book) in catalog.enumerated() {
            if mineByKey.contains(theirKeys[rank]) || book.bookId.map(mineById.contains) == true { continue }
            let series = Place(book)
            // Another edition of a book that's there already: yours, or one more people read.
            if let series, let position = series.position, groups[series.key]?.tiles.contains(where: { $0.position == position }) == true { continue }
            place(AuthorTile(book, position: series?.position, rank: rank), in: series)
        }

        var found: [Series] = []
        for key in order {
            guard let group = groups[key] else { continue }
            // One book of a series isn't a row of its own.
            if group.tiles.count < 2 {
                loose += group.tiles.map { $0.withoutPosition() }
                continue
            }
            let tiles = group.tiles.sorted(by: Self.inOrder)
            // As the Library counts a series: what the catalog says, or as many as we know of.
            let highest = Int(tiles.compactMap(\.position).max() ?? 0)
            let read = max(finished[key] ?? 0, tiles.filter { $0.status == "finished" }.count)
            found.append(Series(key: key, name: group.name, read: read, total: max(group.count, highest, tiles.count, read), tiles: tiles))
        }
        // In the order they were added: yours by latest touched, then the most read. One you're in the middle of leads.
        func isReading(_ s: Series) -> Bool { s.tiles.contains { $0.status == "reading" } }
        series = found.filter(isReading) + found.filter { !isReading($0) }
        standalone = AuthorSort.read.sorted(loose)
        upNext = Self.next(in: series)
        numbers = Self.numbers(of: mine)
        banner = Self.banner(mine: mine, tiles: series.flatMap(\.tiles) + loose)
    }

    /// Books you've finished in each series, by any author: a series can change hands.
    static func readInSeries(_ shelf: [ShelfEntry]) -> [String: Int] {
        var out: [String: Int] = [:]
        for entry in shelf where entry.status == "finished" {
            if let series = SeriesShelf.placement(entry.bookcaseSeries) { out[series.key, default: 0] += 1 }
        }
        return out
    }

    private static func inOrder(_ a: AuthorTile, _ b: AuthorTile) -> Bool {
        let places = (a.position ?? .infinity, b.position ?? .infinity)
        if places.0 != places.1 { return places.0 < places.1 }
        if a.rank != b.rank { return a.rank < b.rank }
        return a.plainTitle < b.plainTitle
    }

    /// The next book of the first series you've got into and not finished: the first one you
    /// haven't read or started. Not from a series you gave up on.
    private static func next(in series: [Series]) -> UpNext? {
        for s in series {
            let started = s.tiles.contains { $0.status == "finished" || $0.status == "reading" }
            if !started || s.tiles.contains(where: { $0.status == "did_not_finish" }) { continue }
            if let tile = s.tiles.first(where: { $0.position != nil && ($0.status == nil || $0.status == "want_to_read") }) {
                return UpNext(tile: tile, series: s.name)
            }
        }
        return nil
    }

    private static func numbers(of mine: [ShelfEntry]) -> Numbers {
        let read = mine.filter { $0.status == "finished" }
        let ratings = mine.compactMap(\.rating).filter { $0 > 0 }
        var numbers = Numbers()
        numbers.read = read.count
        numbers.pages = read.reduce(0) { $0 + ($1.totalPages ?? $1.book.pageCount ?? 0) }
        if !ratings.isEmpty {
            let stars = Double(ratings.reduce(0, +)) / Double(ratings.count) / 2
            numbers.average = (stars * 10).rounded() / 10
        }
        return numbers
    }

    /// Your covers first, then the most read.
    private static func banner(mine: [ShelfEntry], tiles: [AuthorTile]) -> [AuthorTile] {
        var order: [String: Int] = [:]
        for (index, entry) in mine.enumerated() { order[entry.id.uuidString] = index - mine.count }
        let picked = tiles.filter { $0.coverUrl?.isEmpty == false }
            .sorted { (order[$0.id] ?? $0.rank) < (order[$1.id] ?? $1.rank) }
            .prefix(FavoriteBooks.bannerMax)
        return picked.count < FavoriteBooks.bannerMin ? [] : Array(picked)
    }

    /// "Born 1947" for someone living, "1835–1910" otherwise.
    static func life(_ years: String?) -> String? {
        guard let years, !years.isEmpty else { return nil }
        let parts = years.split(separator: "–", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, parts[1].isEmpty, parts[0].count == 4, Int(parts[0]) != nil { return "Born \(parts[0])" }
        return years
    }
}

/// One cover on the page: yours (`entry` set), or one from the catalog.
struct AuthorTile: Equatable, Identifiable {
    static let unranked = 1_000_000

    let id: String
    let title: String
    let authors: [String]
    let coverUrl: String?
    /// Your copy's page; a catalog book gets one when it's opened.
    let bookId: UUID?
    let status: String?
    let rating: Int?
    let year: Int?
    /// Its number in the series it's shown in.
    private(set) var position: Double?
    /// How many of the author's books are read more than this one (the catalog's order).
    let rank: Int
    /// What the catalog said, for adding the book.
    let candidate: BookCandidate?
    /// Your copy, for its menu.
    let entry: ShelfEntry?

    /// `year` is when it first came out, which the catalog knows; your copy may be a later edition.
    init(_ entry: ShelfEntry, position: Double?, rank: Int?, year: Int?) {
        id = entry.id.uuidString
        title = entry.book.title
        authors = entry.book.authors
        coverUrl = entry.coverUrl
        bookId = entry.book.id
        status = entry.status
        rating = entry.rating
        self.year = year ?? entry.book.publishedYear
        self.position = position
        self.rank = rank ?? Self.unranked
        candidate = nil
        self.entry = entry
    }

    init(_ book: BookCandidate, position: Double?, rank: Int) {
        id = book.id
        title = book.title
        authors = book.authors
        coverUrl = book.coverUrl
        bookId = book.bookId
        status = book.shelf
        rating = nil
        year = book.publishedYear
        self.position = position
        self.rank = rank
        candidate = book
        entry = nil
    }

    /// The same book standing on its own, where its number says nothing.
    func withoutPosition() -> AuthorTile {
        var tile = self
        tile.position = nil
        return tile
    }

    var coverURL: URL? { coverUrl.flatMap(URL.init(string:)) }

    /// Under a cover in a series: "3", "4 · Reading", or nothing for one without a number.
    var seriesLabel: String {
        var parts: [String] = []
        if let position { parts.append(seriesNumber(position)) }
        if status == "reading" { parts.append("Reading") }
        return parts.joined(separator: " · ")
    }

    /// What VoiceOver says for a cover: "The Waste Lands, book 3, Read".
    var spoken: String {
        var parts = [title]
        if let position { parts.append("book \(seriesNumber(position))") }
        if let status {
            if let label = SearchMatch.statusLabel(status) { parts.append(label) }
        } else {
            parts.append("Not in your library")
        }
        return parts.joined(separator: ", ")
    }

    /// For putting titles in order: without "The", "A" or "An".
    var plainTitle: String {
        title.lowercased().replacingOccurrences(of: #"^(the|a|an)\s+"#, with: "", options: .regularExpression)
    }
}

/// The order of an author's standalone books (AUTHOR_SORTS on the website).
enum AuthorSort: String, CaseIterable, Identifiable {
    case read, new, title
    var id: String { rawValue }

    var label: String {
        switch self {
        case .read: "Most read"
        case .new: "Newest"
        case .title: "Title"
        }
    }

    /// A book without a cover or a year comes after those with one.
    func sorted(_ tiles: [AuthorTile]) -> [AuthorTile] {
        func mostRead(_ a: AuthorTile, _ b: AuthorTile) -> Bool {
            let covers = (a.coverUrl != nil, b.coverUrl != nil)
            if covers.0 != covers.1 { return covers.0 }
            if a.rank != b.rank { return a.rank < b.rank }
            return a.plainTitle < b.plainTitle
        }
        return tiles.sorted { a, b in
            switch self {
            case .read: return mostRead(a, b)
            case .new:
                let years = (a.year ?? 0, b.year ?? 0)
                return years.0 == years.1 ? mostRead(a, b) : years.0 > years.1
            case .title:
                return a.plainTitle < b.plainTitle
            }
        }
    }
}
