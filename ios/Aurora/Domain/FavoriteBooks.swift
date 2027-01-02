import Foundation

/// The books behind a profile's favorites: a stack of covers for each favorite author and
/// series, how many of them there are, and the band of covers behind the reader's name (the
/// banner). Worked out from the shelf the viewer may already see, so nothing here shows a book
/// the bookcase below wouldn't; where the shelf isn't shared, favorites are names and the banner
/// is the Top 8 the database sends for that viewer.
/// Mirrors src/domain/favorite-books.ts; tests on both sides use the same cases.
struct FavoriteBooks: Equatable {
    /// How many covers a favorite's stack shows.
    static let stackSize = 4
    /// The most covers the banner holds, and the fewest it takes: with less than a row, the header stays plain.
    static let bannerMax = 14
    static let bannerMin = 5

    struct Stack: Equatable, Identifiable {
        /// The favorite as its owner wrote it.
        let name: String
        let books: [SpaceBook]
        /// An author's "12 read", or how many are on the shelf when none is read yet; a series'
        /// "4 in library".
        let detail: String
        /// A series' key in the bookcase, which can be of another name for the same series.
        var key = ""
        var id: String { name }
    }

    private(set) var authors: [Stack] = []
    private(set) var series: [Stack] = []
    /// Favorites with no book on the shelf: shown by name.
    private(set) var otherAuthors: [String] = []
    private(set) var otherSeries: [String] = []
    /// The covers behind the name: the Top 8 in its order, then the favorite authors and series
    /// taking turns, then the reader's best-rated finished books. Only books with a cover, none
    /// twice. Empty when there are too few to fill a row.
    private(set) var banner: [SpaceBook] = []

    init<Item: BookcaseItem>(topBooks: [SpaceBook], favorites: Favorites, shelf: [Item]) {
        var groups: [[Item]] = []
        for name in favorites.authors {
            let entries = Self.byAuthor(shelf, name)
            guard !entries.isEmpty else { otherAuthors.append(name); continue }
            let read = entries.filter { $0.status == "finished" }.count
            authors.append(Stack(name: name, books: entries.prefix(Self.stackSize).map(Self.spaceBook),
                                 detail: read > 0 ? "\(read) read" : Bookcase.countLabel(entries.count)))
            groups.append(entries)
        }
        let shelves = favorites.series.isEmpty ? [] : SeriesShelf.shelves(shelf).series
        for name in favorites.series {
            let key = SeriesShelf.key(name)
            guard !key.isEmpty, let found = shelves.first(where: { $0.keys.contains(key) }) else { otherSeries.append(name); continue }
            series.append(Stack(name: name, books: found.entries.prefix(Self.stackSize).map(Self.spaceBook),
                                detail: "\(found.entries.count) in library", key: found.key))
            groups.append(found.entries)
        }

        var picked: [SpaceBook] = []
        var seen: Set<UUID> = []
        func add(_ book: SpaceBook) {
            guard book.coverUrl?.isEmpty == false, picked.count < Self.bannerMax, seen.insert(book.id).inserted else { return }
            picked.append(book)
        }
        topBooks.forEach(add)
        for place in 0..<(groups.map(\.count).max() ?? 0) {
            for group in groups where place < group.count { add(Self.spaceBook(group[place])) }
        }
        if picked.count < Self.bannerMax {
            shelf.filter { $0.status == "finished" }.sorted(by: Self.showsFirst).forEach { add(Self.spaceBook($0)) }
        }
        banner = picked.count < Self.bannerMin ? [] : picked
    }

    private static func spaceBook<Item: BookcaseItem>(_ item: Item) -> SpaceBook {
        SpaceBook(id: item.bookcaseBookId, title: item.bookcaseTitle, authors: item.bookcaseAuthors, coverUrl: item.bookcaseCoverAddress)
    }

    private static func byAuthor<Item: BookcaseItem>(_ shelf: [Item], _ name: String) -> [Item] {
        let key = SearchMatch.authorKey(name)
        guard !key.isEmpty else { return [] }
        return shelf.filter { $0.bookcaseAuthors.contains { SearchMatch.authorKey($0) == key } }.sorted(by: showsFirst)
    }

    /// Best first: a book with a cover, then read before not, the higher rating, the latest touched, and the title.
    private static func showsFirst<Item: BookcaseItem>(_ a: Item, _ b: Item) -> Bool {
        let covers = (a.bookcaseCoverAddress != nil, b.bookcaseCoverAddress != nil)
        if covers.0 != covers.1 { return covers.0 }
        let ranks = (rank(a.status), rank(b.status))
        if ranks.0 != ranks.1 { return ranks.0 < ranks.1 }
        if a.rating ?? 0 != b.rating ?? 0 { return a.rating ?? 0 > b.rating ?? 0 }
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
        return a.bookcaseTitle < b.bookcaseTitle
    }

    private static func rank(_ status: String) -> Int {
        switch status {
        case "finished": 0
        case "reading": 1
        case "want_to_read": 2
        default: 3
        }
    }
}

/// A number a profile sets big over a word or two: "57" books read. In the header and in the
/// reader portrait (ReaderPortrait.numbers), and on an author's page.
struct BigNumber: Equatable, Identifiable {
    let value: Int
    let label: String
    /// Shown in place of `value`, for a year ("2024", not "2,024").
    var text: String? = nil
    /// Set for a rating, which shows in place of `value`: "4.2" and a star.
    var stars: Double? = nil
    /// What it opens on a profile: the books it counts, or the trophies. Nil: it's only a number.
    var opens: Opens? = nil
    var id: String { label }

    enum Opens { case books, year, reading, trophies }

    /// The header's: books read, read this year, being read now, and trophies earned. `summary` is
    /// reader_summary()'s, nil for someone who may not see the reading. A zero is left out.
    /// `datesShown` is false for a reader who keeps from others when they read each book: this
    /// year's books can't be listed then. Trophies count also when their Achievements card is
    /// hidden: that tidies the page, and who may see them is the library's privacy setting.
    static func header(summary: ReaderSummary?, statuses: [String], trophies: Int, datesShown: Bool = true) -> [BigNumber] {
        guard let summary else { return [] }
        return [
            BigNumber(value: summary.booksAllTime, label: summary.booksAllTime == 1 ? "book read" : "books read", opens: .books),
            BigNumber(value: summary.booksThisYear, label: "this year", opens: datesShown ? .year : nil),
            BigNumber(value: statuses.filter { $0 == "reading" }.count, label: "reading now", opens: .reading),
            BigNumber(value: trophies, label: trophies == 1 ? "trophy" : "trophies", opens: .trophies),
        ].filter { $0.value > 0 }
    }
}
