import Foundation

/// "Group by" for your own Library: which shelves the bookcase is cut into (years, status,
/// series, authors, genres, your own shelves), the order inside each, and whether every series shows
/// as one stack. Mirrors src/domain/arrangement.ts, so the app and the website arrange the
/// same way. The choice is kept per device (here: an app setting). A profile's bookcase is
/// arranged the same way by its owner (ProfileBookcase). A custom shelf opened on its own
/// still uses the plain sorts (BookcaseSort).
enum ArrangeBy: String, CaseIterable, Identifiable {
    /// In the order Group by lists them: Status, how a Library and a profile start, first.
    case status, year, series, author, genre, shelves
    var id: String { rawValue }

    var label: String {
        switch self {
        case .status: return "Status"
        case .year: return "Year read"
        case .series: return "Series"
        case .author: return "Author"
        case .genre: return "Genre"
        case .shelves: return "My shelves"
        }
    }

    /// The orders an arrangement offers. Your own order lives inside a Library section (a
    /// status, Read books by year or as one shelf) or a custom shelf, so only those
    /// arrangements have it. Series shelves are always in reading order.
    var orders: [InsideOrder] {
        switch self {
        case .series: return []
        case .year, .status, .shelves: return InsideOrder.allCases
        case .author, .genre: return InsideOrder.allCases.filter { $0 != .mine }
        }
    }
}

/// The order of the books inside each shelf. `mine` is your own drag-and-drop order: until you
/// move a book, Read books go by when you finished them and the rest by latest change.
enum InsideOrder: String, CaseIterable, Identifiable {
    case mine, recent, title, rating
    var id: String { rawValue }

    var label: String {
        switch self {
        case .mine: return "My order"
        case .recent: return "Recently updated"
        case .title: return "Title"
        case .rating: return "Rating"
        }
    }
}

/// A Library starts as one shelf per status, Read books by date read until you move one.
struct LibraryArrangement: Equatable {
    var by: ArrangeBy = .status
    var order: InsideOrder = .mine
    /// Every series with two or more books on a shelf shows as one stack.
    var stackSeries = false

    /// The arrangement with an order it offers (falling back to its first), so stale choices still work.
    var normalized: LibraryArrangement {
        let orders = by.orders
        guard let first = orders.first, !orders.contains(order) else { return self }
        return LibraryArrangement(by: by, order: first, stackSeries: stackSeries)
    }

    /// "Year read · series stacked": the arrangement in a few words.
    var summary: String { by.label + (stackSeries ? " · series stacked" : "") }

    /// The arrangement that shows what one of the old Library sorts did (the saved sort from
    /// before Group by).
    init(sort: BookcaseSort) {
        switch sort {
        case .custom: self.init(by: .year, order: .mine)
        case .recent, .finished: self.init(by: .year, order: .recent)
        case .title: self.init(by: .status, order: .title)
        case .rating: self.init(by: .status, order: .rating)
        case .author: self.init(by: .author, order: .recent)
        case .series: self.init(by: .series, order: .recent)
        }
    }

    init(by: ArrangeBy = .status, order: InsideOrder = .mine, stackSeries: Bool = false) {
        self.by = by
        self.order = order
        self.stackSeries = stackSeries
    }

    /// What a phone that hasn't chosen yet starts with: its old Library sort, as an arrangement.
    static func migrated(from defaults: UserDefaults = .standard) -> LibraryArrangement {
        guard let old = defaults.string(forKey: "library.sort").flatMap(BookcaseSort.init(rawValue:)) else { return LibraryArrangement() }
        return LibraryArrangement(sort: old)
    }
}

/// Why a book can't be put where it was dropped, and the arrangement where it could. Mirrors
/// orderOffer in src/domain/arrangement.ts.
struct OrderOffer: Equatable {
    /// "Sorted by title", "Grouped by author".
    let why: String
    var button = "Use My order"
    /// What the whole Library changes to; nil for one shelf, which only changes its sort.
    var arrangement: LibraryArrangement?
    /// The same shelves in My order, so the book can also go where it was dropped.
    var places = true
}

extension LibraryArrangement {
    /// Nil in My order, where books stay where they're dropped.
    var orderOffer: OrderOffer? {
        let now = normalized
        guard now.by.orders.contains(.mine) else {
            return OrderOffer(why: "Grouped by \(now.by.label.lowercased())", button: "Group by \(ArrangeBy.status.label)",
                              arrangement: LibraryArrangement(stackSeries: now.stackSeries), places: false)
        }
        guard now.order != .mine, let sort = BookcaseSort(rawValue: now.order.rawValue) else { return nil }
        return OrderOffer(why: sort.note, arrangement: LibraryArrangement(by: now.by, order: .mine, stackSeries: now.stackSeries))
    }
}

/// "series.recent.1": what the app setting (and the website's cookie) holds. Anything
/// unreadable is the default.
extension LibraryArrangement: RawRepresentable {
    init?(rawValue: String) {
        let parts = rawValue.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let by = parts.first.flatMap(ArrangeBy.init(rawValue:)) else {
            self.init()
            return
        }
        let order = parts.count > 1 ? InsideOrder(rawValue: parts[1]) : nil
        self = LibraryArrangement(by: by, order: order ?? .mine, stackSeries: parts.count > 2 && parts[2] == "1").normalized
    }

    var rawValue: String { "\(by.rawValue).\(order.rawValue).\(stackSeries ? 1 : 0)" }
}

/// Section ids the arrangements add to Bookcase.sections' ("reading", "finished-2024", "series-…").
extension Bookcase {
    static let allSeriesId = "series"
    static let singleAuthorsId = "author-single"
    static let noGenreId = "genre-none"
    static let unshelvedId = "unshelved"

    /// The id of the section that shows one of your custom shelves (My shelves).
    static func shelfSectionId(_ shelf: UUID) -> String { "shelf-\(shelf.uuidString)" }

    /// Books in one of the plain orders. "Recently updated" leads with what you finished last
    /// for Read books (as the year shelves do) and with the latest change for the rest.
    private static func inOrder<T: BookcaseItem>(_ list: [T], _ order: InsideOrder) -> [T] {
        switch order {
        case .title: return sort(list, by: .title)
        case .rating: return sort(list, by: .rating)
        case .mine, .recent: return sort(list, by: list.allSatisfy { $0.status == "finished" } ? .finished : .recent)
        }
    }

    private static func author<T: BookcaseItem>(of e: T) -> String {
        e.bookcaseAuthors.first?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    /// "le guin ursula k. le guin": authors by last name, as the Author sort does.
    private static func authorSortKey(_ name: String) -> String {
        "\(name.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? "") \(name)".lowercased()
    }

    /// One of the shelves every arrangement keeps (Reading now, Want to read, Didn't finish),
    /// or nothing when it has no books. "My order" is your own order within the shelf.
    private static func statusShelf<T: BookcaseItem>(_ entries: [T], _ status: String, _ order: InsideOrder, libraryOrder: [UUID: Int]) -> [Section<T>] {
        let list = entries.filter { $0.status == status }
        guard !list.isEmpty else { return [] }
        let sorted = order == .mine ? inLibraryOrder(sort(list, by: .recent), libraryOrder) : inOrder(list, order)
        return [Section(id: status, title: statusTitles[status] ?? status, entries: sorted)]
    }

    /// Your Library cut into shelves by an arrangement. Empty shelves are left out.
    ///
    /// Every arrangement keeps Reading now first and Want to read and Didn't finish last, each
    /// its own shelf: what you arrange by is how the books you've READ are cut, so the books
    /// you only want to read never mix in with them.
    /// - year: Read in each year (newest first).
    /// - status: Read as one shelf; in your own order it goes by date read until you move a
    ///   book (`readOrder`: the book's read_position, apart from its place within a year).
    /// - series: a shelf per series in reading order, or with `stackSeries` one "Series" shelf
    ///   whose series each show as a stack (see libraryLayout); then the books in no series.
    ///   A series shelf's "2 of 5 read · Next up" line and "+ Add" slots still count every
    ///   book of the series you have, whatever its status.
    /// - author: a shelf per author with two or more books, most books first; then the rest.
    /// - genre: a shelf per genre (see Genres.of: your own pick for the copy, else the
    ///   catalog's), most books first; then the books with no genre yet.
    /// - shelves: your custom shelves in your order, each with every book you put on it
    ///   whatever its status (a book on two shelves shows on both); the status shelves then
    ///   hold only the books on no shelf.
    /// `libraryOrder` is your own place for books within a Library section, `readOrder` on the
    /// one Read shelf; `shelves` your custom shelves with their books in your order. Mirrors arrangedSections in
    /// src/domain/arrangement.ts.
    static func arrangedSections<T: BookcaseItem>(_ entries: [T], _ arrangement: LibraryArrangement,
                                                  missing: [String: [MissingSeriesBook]] = [:], libraryOrder: [UUID: Int] = [:],
                                                  readOrder: [UUID: Int] = [:],
                                                  shelves: [(id: UUID, name: String, entryIds: [UUID])] = []) -> [Section<T>] {
        let a = arrangement.normalized
        let read = entries.filter { $0.status == "finished" }
        // Series shelves have no order of their own; the shelves around them lead with the latest.
        let kept: InsideOrder = a.by == .series && a.order != .mine ? .recent : a.order
        /// The Read shelves of an arrangement between the shelves every arrangement keeps.
        func around(_ shelves: [Section<T>], from: [T]? = nil) -> [Section<T>] {
            let all = from ?? entries
            return statusShelf(all, "reading", kept, libraryOrder: libraryOrder) + shelves
                + statusShelf(all, "want_to_read", kept, libraryOrder: libraryOrder)
                + statusShelf(all, "did_not_finish", kept, libraryOrder: libraryOrder)
        }
        switch a.by {
        case .year:
            if a.order == .mine { return sections(entries, sort: .custom, order: libraryOrder) }
            let byYear = sections(entries, sort: .recent)
            guard a.order != .recent else { return byYear }
            return byYear.map { Section(id: $0.id, title: $0.title, entries: inOrder($0.entries, a.order)) }
        case .status:
            if a.order == .mine {
                // Unplaced books first, most recently finished first; then the ones you moved.
                let shelf = inLibraryOrder(sort(read, by: .finished), readOrder)
                return around(shelf.isEmpty ? [] : [Section(id: "finished", title: statusTitles["finished"] ?? "Read", entries: shelf)])
            }
            return ["reading", "finished", "want_to_read", "did_not_finish"]
                .map { status in Section(id: status, title: statusTitles[status] ?? status, entries: inOrder(entries.filter { $0.status == status }, a.order)) }
                .filter { !$0.entries.isEmpty }
        case .series:
            // Summaries and gaps come from every book of a series; the shelves show the Read ones.
            let all = SeriesShelf.shelves(entries, missing: missing)
            let series = all.series
                .map { (shelf: $0, read: $0.entries.filter { $0.status == "finished" }) }
                .filter { !$0.read.isEmpty }
            let standalone = all.standalone.filter { $0.status == "finished" }
            var result: [Section<T>] = []
            if a.stackSeries {
                if !series.isEmpty {
                    result.append(Section(id: allSeriesId, title: "Series", entries: series.flatMap(\.read), count: "\(series.count) series"))
                }
            } else {
                result = series.map { Section(id: "series-\($0.shelf.key)", title: $0.shelf.name, entries: $0.read, summary: $0.shelf.summary, missing: $0.shelf.missing, seriesKey: $0.shelf.key) }
            }
            if !standalone.isEmpty {
                result.append(Section(id: "standalone", title: series.isEmpty ? "No series found yet" : "Not in a series", entries: standalone))
            }
            return around(result)
        case .author:
            var groups: [String: [T]] = [:]
            var seen: [String] = []
            for e in read {
                let key = author(of: e).lowercased()
                if groups[key] == nil { seen.append(key) }
                groups[key, default: []].append(e)
            }
            let named = seen.enumerated()
                .filter { !$0.element.isEmpty && (groups[$0.element]?.count ?? 0) >= 2 }
                .map { (offset: $0.offset, key: $0.element, name: author(of: groups[$0.element]![0]), list: groups[$0.element]!) }
                .sorted { x, y in
                    if x.list.count != y.list.count { return x.list.count > y.list.count }
                    let kx = authorSortKey(x.name), ky = authorSortKey(y.name)
                    return kx != ky ? kx < ky : x.offset < y.offset
                }
            var result = named.map { shelf in
                Section(id: "author-" + shelf.key.replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: "-", options: .regularExpression),
                        title: shelf.name, entries: inOrder(shelf.list, a.order))
            }
            let shelved = Set(named.flatMap { $0.list.map(\.id) })
            let rest = read.filter { !shelved.contains($0.id) }
            if !rest.isEmpty {
                result.append(Section(id: singleAuthorsId, title: named.isEmpty ? "Authors" : "One book each", entries: inOrder(rest, a.order)))
            }
            return around(result)
        case .genre:
            var groups: [String: [T]] = [:]
            var none: [T] = []
            for e in read {
                if let slug = e.bookcaseGenre { groups[slug, default: []].append(e) } else { none.append(e) }
            }
            var result = groups
                .sorted { x, y in x.value.count != y.value.count ? x.value.count > y.value.count : Genres.rank(x.key) < Genres.rank(y.key) }
                .map { Section(id: "genre-\($0.key)", title: Genres.label($0.key), entries: inOrder($0.value, a.order)) }
            if !none.isEmpty {
                result.append(Section(id: noGenreId, title: result.isEmpty ? "No genres found yet" : "No genre yet", entries: inOrder(none, a.order)))
            }
            return around(result)
        case .shelves:
            let byId = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var result: [Section<T>] = []
            var shelved = Set<UUID>()
            for shelf in shelves {
                let own = shelf.entryIds.compactMap { byId[$0] }
                guard !own.isEmpty else { continue }
                shelved.formUnion(own.map(\.id))
                result.append(Section(id: shelfSectionId(shelf.id), title: shelf.name, entries: a.order == .mine ? own : inOrder(own, a.order)))
            }
            // Your shelves hold what you put on them; the status shelves get the books on none.
            let rest = entries.filter { !shelved.contains($0.id) }
            let unshelved = rest.filter { $0.status == "finished" }
            if !unshelved.isEmpty {
                result.append(Section(id: unshelvedId, title: result.isEmpty ? "No shelves yet" : "Not on a shelf",
                                      entries: inOrder(unshelved, a.order == .mine ? .recent : a.order)))
            }
            return around(result, from: rest)
        }
    }
}
