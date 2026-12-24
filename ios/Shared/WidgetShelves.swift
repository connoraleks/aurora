import Foundation

/// The shelves the bookshelf widget can show, how their books are put in order, and how covers
/// fit on its boards. Plain data and numbers, so the app that writes them, the widget that draws
/// them and the tests share it.
extension WidgetSnapshot {
    /// A shelf the bookshelf widget can show besides this year's (which is `finished`): one of
    /// the Library's own, or one the reader made.
    struct Shelf: Codable, Equatable {
        /// A `ShelfID`, or a custom shelf's id in lowercase.
        let id: String
        /// What the reader calls it (a custom shelf's name).
        let name: String
        /// How many books are on it; `books` may hold fewer.
        let count: Int
        /// Its books in their usual order, as places in the snapshot's `shelfBooks`.
        let books: [Int]
    }

    /// The shelves that are always there.
    enum ShelfID {
        static let year = "year"
        static let read = "read"
        static let favorites = "favorites"
        static let reading = "reading"
        static let wantToRead = "want_to_read"
        /// In the order Edit Widget lists them.
        static let all = [year, read, favorites, reading, wantToRead]

        static func name(_ id: String) -> String? {
            switch id {
            case year: "Finished this year"
            case read: "All the books I've read"
            case favorites: "My favorites"
            case reading: "Reading now"
            case wantToRead: "Want to read"
            default: nil
            }
        }
    }

    /// The most books kept for one shelf: about as many of the thinnest spines as a large widget holds.
    static let shelfLimit = 72

    /// What one bookshelf widget stands on its boards.
    struct ShelfContents: Equatable {
        /// The heading when the reader hasn't written their own.
        let title: String
        /// "22 of 28", "143 books".
        let count: String
        /// The books in their usual order.
        let books: [Spine]
        /// When they don't all fit, the end of the list stays (the latest finished) instead of its start.
        let keepsLast: Bool
        /// The book being read stands at the end.
        let showsReading: Bool
        /// Outlines for books still to go.
        let empties: Int
    }

    /// The shelf with this id, or nil when the snapshot doesn't have it (a custom shelf that was
    /// deleted, or an app that hasn't been opened since shelves were added).
    func contents(of id: String, year: Int) -> ShelfContents? {
        if id == ShelfID.year {
            let books = finished ?? []
            // The shelf counts books: a pages or hours goal has no number of spines to aim for.
            let target = goal.flatMap { $0.countsBooks ? $0.target : nil }
            return ShelfContents(title: "\(String(goal?.year ?? year)) shelf",
                                 count: target.map { "\(books.count) of \($0)" } ?? "\(books.count) finished",
                                 books: books, keepsLast: true, showsReading: true, empties: max(0, (target ?? 0) - books.count))
        }
        guard let shelf = shelves?.first(where: { $0.id == id }) else { return nil }
        let pool = shelfBooks ?? []
        let books = shelf.books.compactMap { pool.indices.contains($0) ? pool[$0] : nil }
        return ShelfContents(title: id == ShelfID.read ? "Books I've read" : ShelfID.name(id) ?? shelf.name,
                             count: shelf.count == 1 ? "1 book" : "\(shelf.count) books",
                             books: books,
                             keepsLast: id == ShelfID.read || id == ShelfID.favorites,
                             showsReading: id == ShelfID.read || id == ShelfID.reading,
                             empties: 0)
    }
}

/// How the bookshelf widget puts its books in order.
enum WidgetShelfOrder: String, CaseIterable, Sendable {
    /// As the shelf has them: finished books by the day they were finished, the reader's own
    /// order on the others.
    case usual
    case newest, author, series, title, color

    /// The books' places in `books`, in the order they stand.
    func arranged(_ books: [WidgetSnapshot.Spine]) -> [Int] {
        func sorted<K: Comparable>(_ keys: [K]) -> [Int] {
            books.indices.sorted { keys[$0] != keys[$1] ? keys[$0] < keys[$1] : $0 < $1 }
        }
        switch self {
        case .usual:
            return Array(books.indices)
        case .newest:
            // The latest finished first; books with no finish date after them, as they were.
            return books.indices.sorted {
                let a = books[$0].finishedOn ?? "", b = books[$1].finishedOn ?? ""
                return a != b ? a > b : (a.isEmpty ? $0 < $1 : $0 > $1)
            }
        case .author:
            return sorted(books.map { Self.authorKey($0.author) + " " + Self.titleKey($0.title) })
        case .series:
            // By series, in reading order; books outside a series last, by title (as in the Library).
            return sorted(books.map { book in
                guard let series = book.series else { return "1 " + Self.titleKey(book.title) }
                let place = Int(((book.seriesPlace ?? 9999) * 100).rounded())
                return "0 \(series) \(String(format: "%07d", place)) \(Self.titleKey(book.title))"
            })
        case .title:
            return sorted(books.map { Self.titleKey($0.title) })
        case .color:
            return sorted(books.map { Self.colorKey(WidgetSpines.palette($0.palette, tint: $0.tint, title: $0.title).base) })
        }
    }

    static func titleKey(_ title: String) -> String {
        title.replacingOccurrences(of: #"(?i)^(the|a|an)\s+"#, with: "", options: .regularExpression).lowercased()
    }

    private static func authorKey(_ author: String?) -> String {
        // Books with no author go last.
        guard let author = author?.trimmingCharacters(in: .whitespaces), !author.isEmpty else { return "\u{FFFF}" }
        return "\(author.split(separator: " ").last ?? "") \(author)".lowercased()
    }

    /// Where a spine's color goes along the shelf: the rainbow from red to pink, then the blacks,
    /// greys and whites from dark to light.
    static func colorKey(_ hex: String) -> Double {
        guard let color = SpineColour.RGB(hex: hex) else { return 3 }
        let (h, s, b) = color.hsb
        // Too grey, or too dark, to read as a color.
        if s < 0.18 || b < 0.16 || s * b < 0.1 { return 2 + color.luminance }
        // Crimsons just short of a full turn stand with the reds.
        let hue = h > 0.955 ? h - 1 : h
        return hue + 0.05
    }
}

/// How covers stand on the bookshelf widget's boards.
enum WidgetCovers {
    static let gap = 8.0
    /// How much smaller a cover may get so that one more fits on the board.
    static let squeeze = 0.82

    /// The width of a 2:3 cover on a board `row` points long with `height` points above it, and
    /// the space between two: as tall as the shelf, or a little smaller when that fits one more.
    static func fit(row: Double, height: Double) -> (width: Double, gap: Double) {
        let full = height / 1.5
        guard full > 0, row > 0 else { return (0, gap) }
        let more = ((row + gap) / (full + gap)).rounded(.up)
        let smaller = (row - gap * (more - 1)) / more
        // A hair under, so adding them up again never comes out too long.
        if smaller >= full * squeeze { return (min(full, smaller) - 0.01, gap) }
        let count = more - 1
        guard count > 1 else { return (min(full, row), gap) }
        return (full, (row - full * count) / (count - 1) - 0.01)
    }
}
