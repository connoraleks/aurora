import Foundation

/// "Arrange by" for your own Library: which shelves the bookcase is cut into (years, status,
/// series, authors, your own shelves), the order inside each, and whether every series shows
/// as one stack. Mirrors src/domain/arrangement.ts, so the app and the website arrange the
/// same way. The choice is kept per device (here: an app setting). A custom shelf opened on
/// its own and someone else's profile still use the plain sorts (BookcaseSort).
enum ArrangeBy: String, CaseIterable, Identifiable {
    case year, status, series, author, shelves
    var id: String { rawValue }

    var label: String {
        switch self {
        case .year: return "Year read"
        case .status: return "Status"
        case .series: return "Series"
        case .author: return "Author"
        case .shelves: return "My shelves"
        }
    }

    /// The orders an arrangement offers. Your own order lives inside a Library section (a
    /// status, Read books by year) or a custom shelf, so only those arrangements have it.
    /// Series shelves are always in reading order.
    var orders: [InsideOrder] {
        switch self {
        case .series: return []
        case .year, .shelves: return InsideOrder.allCases
        case .status, .author: return InsideOrder.allCases.filter { $0 != .mine }
        }
    }
}

/// The order of the books inside each shelf. `mine` is your own drag-and-drop order.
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

struct LibraryArrangement: Equatable {
    var by: ArrangeBy = .year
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
    /// before Arrange by).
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

    init(by: ArrangeBy = .year, order: InsideOrder = .mine, stackSeries: Bool = false) {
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

    /// Your Library cut into shelves by an arrangement. Empty shelves are left out.
    /// - year: Reading now, Read in each year (newest first), Want to read, Didn't finish.
    /// - status: the same with Read as one shelf.
    /// - series: a shelf per series in reading order, or with `stackSeries` one "Series" shelf
    ///   whose series each show as a stack (see libraryLayout); then the books in no series.
    /// - author: a shelf per author with two or more books, most books first; then the rest.
    /// - shelves: your custom shelves in your order (a book on two shelves shows on both);
    ///   then the books on none.
    /// `libraryOrder` is your own place for books within a Library section; `shelves` your
    /// custom shelves with their books in your order. Mirrors arrangedSections in
    /// src/domain/arrangement.ts.
    static func arrangedSections<T: BookcaseItem>(_ entries: [T], _ arrangement: LibraryArrangement,
                                                  missing: [String: [MissingSeriesBook]] = [:], libraryOrder: [UUID: Int] = [:],
                                                  shelves: [(id: UUID, name: String, entryIds: [UUID])] = []) -> [Section<T>] {
        let a = arrangement.normalized
        switch a.by {
        case .year:
            if a.order == .mine { return sections(entries, sort: .custom, order: libraryOrder) }
            let byYear = sections(entries, sort: .recent)
            guard a.order != .recent else { return byYear }
            return byYear.map { Section(id: $0.id, title: $0.title, entries: inOrder($0.entries, a.order)) }
        case .status:
            return ["reading", "finished", "want_to_read", "did_not_finish"]
                .map { status in Section(id: status, title: statusTitles[status] ?? status, entries: inOrder(entries.filter { $0.status == status }, a.order)) }
                .filter { !$0.entries.isEmpty }
        case .series:
            guard a.stackSeries else { return sections(entries, sort: .series, missing: missing) }
            let (series, standalone) = SeriesShelf.shelves(entries, missing: missing)
            var result: [Section<T>] = []
            if !series.isEmpty {
                result.append(Section(id: allSeriesId, title: "Series", entries: series.flatMap(\.entries), count: "\(series.count) series"))
            }
            if !standalone.isEmpty {
                result.append(Section(id: "standalone", title: series.isEmpty ? "No series found yet" : "Not in a series", entries: standalone))
            }
            return result
        case .author:
            var groups: [String: [T]] = [:]
            var seen: [String] = []
            for e in entries {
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
            let rest = entries.filter { !shelved.contains($0.id) }
            if !rest.isEmpty {
                result.append(Section(id: singleAuthorsId, title: named.isEmpty ? "Authors" : "One book each", entries: inOrder(rest, a.order)))
            }
            return result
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
            let rest = entries.filter { !shelved.contains($0.id) }
            if !rest.isEmpty {
                result.append(Section(id: unshelvedId, title: result.isEmpty ? "No shelves yet" : "Not on a shelf", entries: inOrder(rest, a.order)))
            }
            return result
        }
    }
}
