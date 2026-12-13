import Foundation

/// Anything that can stand on a bookcase: your own shelf entries and a friend's.
protocol BookcaseItem: Identifiable, Hashable where ID == UUID {
    var id: UUID { get }
    var status: String { get }
    var rating: Int? { get }
    /// YYYY-MM-DD, or nil when the reader doesn't remember.
    var finishedOn: String? { get }
    var updatedAt: String { get }
    var progressPercent: Double { get }
    var bookcaseTitle: String { get }
    var bookcaseAuthors: [String] { get }
    var bookcaseCoverURL: URL? { get }
    var bookcaseBookId: UUID { get }
    /// What sorting by series needs: the reader's fix, the catalog's series, the title.
    var bookcaseSeries: SeriesSource { get }
    /// Marked as a comic (single issue, collected edition, graphic novel or manga).
    var bookcaseIsComic: Bool { get }
}

extension ShelfEntry: BookcaseItem {
    var bookcaseTitle: String { book.title }
    var bookcaseAuthors: [String] { book.authors }
    var bookcaseCoverURL: URL? { coverUrl.flatMap(URL.init(string:)) }
    var bookcaseBookId: UUID { bookId }
    var bookcaseIsComic: Bool { book.comicKind != nil }
    var bookcaseSeries: SeriesSource {
        SeriesSource(ownName: seriesName, ownPosition: seriesPosition, title: book.title, subtitle: book.subtitle,
                     catalogName: book.seriesName, catalogPosition: book.seriesPosition, catalogCount: book.seriesCount)
    }
}

enum BookcaseSort: String, CaseIterable, Identifiable {
    case recent, title, author, series, rating, finished, custom
    var id: String { rawValue }

    /// Sorts for someone else's bookcase; Custom order (your own arrangement) is for your
    /// Library and custom shelves.
    static let general: [BookcaseSort] = [.recent, .title, .author, .series, .rating, .finished]

    var label: String {
        switch self {
        case .recent: return "Recently updated"
        case .title: return "Title"
        case .author: return "Author"
        case .series: return "Series"
        case .rating: return "Rating"
        case .finished: return "Date finished"
        case .custom: return "Custom order"
        }
    }
}

/// Books or comics: a bookcase can show only one. Comics are anything marked as a comic;
/// books are everything else. Mirrors KINDS in src/domain/bookcase.ts.
enum BookcaseKind: String, CaseIterable, Identifiable {
    case books, comics
    var id: String { rawValue }
    var label: String { self == .books ? "Books" : "Comics" }
}

enum BookcaseLayout: String, CaseIterable, Identifiable {
    case covers, list
    var id: String { rawValue }
}

/// Arranging a reader's books for display. Mirrors src/domain/bookcase.ts on the web, so
/// the app and the website show the same sections in the same order.
enum Bookcase {
    struct Section<T: BookcaseItem>: Identifiable {
        let id: String
        let title: String
        let entries: [T]
        /// Set on series shelves when sorting by series: "2 of 5 read · Next up", and "+ Add" slots.
        var summary: String? = nil
        var missing: [MissingSeriesBook] = []
    }

    static let statusTitles: [String: String] = [
        "reading": "Reading now",
        "want_to_read": "Want to read",
        "finished": "Read",
        "did_not_finish": "Didn't finish",
    ]

    static func countLabel(_ n: Int, kind: BookcaseKind? = nil) -> String {
        kind == .comics ? "\(n) \(n == 1 ? "comic" : "comics")" : "\(n) \(n == 1 ? "book" : "books")"
    }

    /// Only the books, or only the comics (nil = everything).
    static func filter<T: BookcaseItem>(_ entries: [T], kind: BookcaseKind?) -> [T] {
        guard let kind else { return entries }
        return entries.filter { $0.bookcaseIsComic == (kind == .comics) }
    }

    /// Whether the Books / Comics choice is worth offering: the bookcase holds both (or one is picked).
    static func offersKindFilter<T: BookcaseItem>(_ entries: [T], kind: BookcaseKind?) -> Bool {
        if kind != nil { return true }
        let comics = entries.filter(\.bookcaseIsComic).count
        return comics > 0 && comics < entries.count
    }

    private static func titleKey(_ title: String) -> String {
        title.replacingOccurrences(of: #"(?i)^(the|a|an)\s+"#, with: "", options: .regularExpression).lowercased()
    }

    private static func authorKey(_ authors: [String]) -> String {
        let name = authors.first?.trimmingCharacters(in: .whitespaces) ?? ""
        let last = name.split(separator: " ").last.map(String.init) ?? ""
        return "\(last) \(name)".lowercased()
    }

    static func sort<T: BookcaseItem>(_ entries: [T], by sort: BookcaseSort) -> [T] {
        let byTitle: (T, T) -> Bool = { titleKey($0.bookcaseTitle) < titleKey($1.bookcaseTitle) }
        switch sort {
        case .title:
            return entries.sorted(by: byTitle)
        case .author:
            return entries.sorted { a, b in
                let ka = authorKey(a.bookcaseAuthors), kb = authorKey(b.bookcaseAuthors)
                return ka != kb ? ka < kb : byTitle(a, b)
            }
        case .series:
            // By series, in reading order; books outside a series last, by title.
            func key(_ e: T) -> String {
                guard let p = SeriesShelf.placement(e.bookcaseSeries) else { return "1" }
                let n = Int(((p.position ?? 9999) * 100).rounded())
                return "0 \(p.key) \(String(repeating: "0", count: max(0, 7 - String(n).count)))\(n)"
            }
            return entries.sorted { a, b in
                let ka = key(a), kb = key(b)
                return ka != kb ? ka < kb : byTitle(a, b)
            }
        case .rating:
            return entries.sorted { a, b in
                let ra = a.rating ?? -1, rb = b.rating ?? -1
                return ra != rb ? ra > rb : byTitle(a, b)
            }
        case .finished:
            return entries.sorted { a, b in
                let fa = a.finishedOn ?? "", fb = b.finishedOn ?? ""
                return fa != fb ? fa > fb : a.updatedAt > b.updatedAt
            }
        case .custom:
            // A custom shelf arrives in the reader's own order; keep it.
            return entries
        case .recent:
            return entries.sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    static let statusFilters = ["reading", "want_to_read", "finished", "did_not_finish"]

    /// Lower case, accents and punctuation dropped, so "bronte" finds "Brontë".
    static func searchKey(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        return folded.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).joined(separator: " ")
    }

    /// Search inside a reader's own library: every word typed has to appear in the title,
    /// subtitle, an author or the series. Optionally only one status, and only books or comics.
    /// Mirrors filterEntries in src/domain/bookcase.ts.
    static func filter<T: BookcaseItem>(_ entries: [T], query: String, status: String? = nil, kind: BookcaseKind? = nil) -> [T] {
        let words = searchKey(query).split(separator: " ")
        if words.isEmpty && status == nil && kind == nil { return entries }
        return entries.filter { e in
            if let status, e.status != status { return false }
            if let kind, e.bookcaseIsComic != (kind == .comics) { return false }
            if words.isEmpty { return true }
            let source = e.bookcaseSeries
            let own = source.ownName ?? ""
            let parts: [String?] = [e.bookcaseTitle, source.subtitle, own.isEmpty ? source.catalogName : own]
            let hay = searchKey((parts.compactMap { $0 } + e.bookcaseAuthors).joined(separator: " "))
            return words.allSatisfy { hay.contains($0) }
        }
    }

    /// Reading now, then what they've read (by year when sorting by date), want to read,
    /// and didn't finish. Empty sections are left out.
    /// `order` is your own place for books within their section (Custom order): placed books
    /// by place, the rest first in the sort's order, so it reads as Recently updated (finished
    /// years by date) until you arrange. Mirrors bookcaseSections in src/domain/bookcase.ts.
    static func sections<T: BookcaseItem>(_ entries: [T], sort requested: BookcaseSort, missing: [String: [MissingSeriesBook]] = [:],
                                          order: [UUID: Int] = [:]) -> [Section<T>] {
        let sort: BookcaseSort = requested == .custom ? .recent : requested
        func own(_ list: [T]) -> [T] { requested == .custom ? inLibraryOrder(list, order) : list }
        if sort == .series {
            // One shelf per series in reading order, then everything else, so no book is hidden.
            let (series, standalone) = SeriesShelf.shelves(entries, missing: missing)
            var sections = series.map { Section(id: "series-\($0.key)", title: $0.name, entries: $0.entries, summary: $0.summary, missing: $0.missing) }
            if !standalone.isEmpty {
                sections.append(Section(id: "standalone", title: series.isEmpty ? "No series found yet" : "Not in a series", entries: standalone))
            }
            return sections
        }
        func of(_ status: String) -> [T] { self.sort(entries.filter { $0.status == status }, by: sort) }
        var sections = [Section(id: "reading", title: statusTitles["reading"]!, entries: own(of("reading")))]
        if sort == .recent || sort == .finished {
            let finished = entries.filter { $0.status == "finished" }
            let groups = Dictionary(grouping: finished) { $0.finishedOn.flatMap { Int($0.prefix(4)) } }
            let years = groups.keys.sorted { a, b in
                switch (a, b) {
                case (nil, _): return false
                case (_, nil): return true
                case let (x?, y?): return x > y
                }
            }
            for year in years {
                sections.append(Section(
                    id: "finished-\(year.map(String.init) ?? "undated")",
                    title: year.map { "Read in \(String($0))" } ?? "Read, date unknown",
                    entries: own(self.sort(groups[year] ?? [], by: .finished))
                ))
            }
        } else {
            sections.append(Section(id: "finished", title: statusTitles["finished"]!, entries: of("finished")))
        }
        sections.append(Section(id: "want_to_read", title: statusTitles["want_to_read"]!, entries: own(of("want_to_read"))))
        sections.append(Section(id: "did_not_finish", title: statusTitles["did_not_finish"]!, entries: own(of("did_not_finish"))))
        return sections.filter { !$0.entries.isEmpty }
    }

    /// The trimmed name, or why it can't be used. Mirrors the database's checks.
    static func validateShelfName(_ name: String, existing: [String]) -> Result<String, ShelfNameError> {
        let trimmed = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if trimmed.isEmpty { return .failure(.blank) }
        if trimmed.count > 60 { return .failure(.tooLong) }
        if existing.contains(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == trimmed.lowercased() }) {
            return .failure(.duplicate)
        }
        return .success(trimmed)
    }

    enum ShelfNameError: Error, LocalizedError {
        case blank, tooLong, duplicate
        var errorDescription: String? {
            switch self {
            case .blank: return "Give the shelf a name."
            case .tooLong: return "Keep shelf names under 60 characters."
            case .duplicate: return "You already have a shelf with that name."
            }
        }
    }
}

// MARK: - Folded sections (mirrors parseCollapsed, toggleCollapsed, sectionsFold in src/domain/bookcase.ts)

extension Bookcase {
    /// Library sections folded shut on this phone are kept by section id ("reading",
    /// "finished-2024", "series-…"): the most recent few dozen, so the setting stays small.
    static let maxCollapsed = 60

    /// The folded section ids stored in the app setting (a JSON list); anything unreadable is none.
    static func parseCollapsed(_ raw: String) -> [String] {
        guard let data = raw.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        var seen = Set<String>()
        let keys = list.compactMap { $0 as? String }.filter { !$0.isEmpty && $0.count <= 200 && seen.insert($0).inserted }
        return Array(keys.suffix(maxCollapsed))
    }

    static func serializeCollapsed(_ keys: [String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: Array(keys.suffix(maxCollapsed))) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Fold or unfold one section: the new list (most recently folded last).
    static func toggleCollapsed(_ keys: [String], _ key: String, collapsed: Bool) -> [String] {
        let rest = keys.filter { $0 != key }
        return Array((collapsed ? rest + [key] : rest).suffix(maxCollapsed))
    }

    /// Whether the Library's sections can be folded: the whole Library, not one shelf or
    /// stack, and not a search or status filter (matches in a folded section would be hidden).
    static func sectionsFold(shelf: Bool, stack: Bool, searching: Bool) -> Bool {
        !shelf && !stack && !searching
    }
}

// MARK: - Dropping a book on a section (mirrors sectionDrop in src/domain/bookcase.ts)

enum SectionDrop: Equatable {
    /// Move to Reading now, Want to read or Didn't finish.
    case status(String)
    /// Read, on no remembered date.
    case undated
    /// Read: ask for the day, starting from this YYYY-MM-DD.
    case pickDate(String)
}

extension Bookcase {
    /// Sections that take a dropped book: the status ones, not series shelves.
    static func sectionTakesDrops(_ id: String) -> Bool {
        id == "finished" || id.hasPrefix("finished-") || ["reading", "want_to_read", "did_not_finish"].contains(id)
    }

    /// Dropping a book on a section: move it to that status, or to Read in that year (asking
    /// for the day) or Read with no date. Nil when it's already there. `today` is the reader's
    /// YYYY-MM-DD. A book moved to another year keeps its month and day where it can.
    static func sectionDrop(_ id: String, status: String, finishedOn: String?, today: String) -> SectionDrop? {
        switch id {
        case "reading", "want_to_read", "did_not_finish":
            return status == id ? nil : .status(id)
        case "finished-undated":
            return status == "finished" && finishedOn == nil ? nil : .undated
        case "finished":
            return status == "finished" ? nil : .pickDate(finishedOn ?? today)
        default:
            guard id.hasPrefix("finished-") else { return nil }
            let year = String(id.dropFirst("finished-".count))
            guard year.count == 4, let yearNumber = Int(year) else { return nil }
            if status == "finished", finishedOn?.hasPrefix(year) == true { return nil }
            let monthDay = finishedOn.map { String($0.dropFirst(4)) }
            if today.hasPrefix(year) {
                if let monthDay, year + monthDay <= today { return .pickDate(year + monthDay) }
                return .pickDate(today)
            }
            // Feb 29 doesn't exist in most years.
            if monthDay == "-02-29" && yearNumber % 4 != 0 { return .pickDate("\(year)-02-28") }
            return .pickDate(year + (monthDay ?? "-12-31"))
        }
    }
}

extension Bookcase {
    /// Home's order for the Reading books: the one the reader was last in first (read in the
    /// app, logged progress on, or started), then by last update. The first is Home's main
    /// book, its backdrop and the widgets' book. Mirrors byRecentActivity in src/domain/bookcase.ts.
    /// Compared to the second: the server's timestamps differ only in fractional digits after that.
    static func byRecentActivity(_ list: [ShelfEntry]) -> [ShelfEntry] {
        byRecentActivity(list, lastActive: \.lastActiveAt, updated: \.updatedAt)
    }

    static func byRecentActivity<T>(_ list: [T], lastActive: (T) -> String?, updated: (T) -> String) -> [T] {
        func second(_ s: String?) -> String { s.map { String($0.prefix(19)) } ?? "" }
        return list.enumerated()
            .sorted { a, b in
                let la = second(lastActive(a.element)), lb = second(lastActive(b.element))
                if la != lb { return la > lb }
                let ua = second(updated(a.element)), ub = second(updated(b.element))
                return ua != ub ? ua > ub : a.offset < b.offset
            }
            .map(\.element)
    }

    /// Placed books (by place) after unplaced ones, each group keeping `list`'s order.
    static func inLibraryOrder<T: Identifiable>(_ list: [T], _ order: [UUID: Int]) -> [T] where T.ID == UUID {
        guard !order.isEmpty else { return list }
        return list.enumerated()
            .sorted { a, b in
                let pa = order[a.element.id] ?? 0, pb = order[b.element.id] ?? 0
                return pa != pb ? pa < pb : a.offset < b.offset
            }
            .map(\.element)
    }
}

// MARK: - Stacks (mirrors sectionItems, stackName, librarySectionKey in src/domain/bookcase.ts)

extension Bookcase {
    /// One tile of a Library section: a book, or a stack of books grouped like an iPhone folder.
    enum SectionItem<T: BookcaseItem>: Identifiable {
        case book(T)
        case stack(id: UUID, name: String, entries: [T])
        var id: UUID {
            switch self {
            case .book(let e): return e.id
            case .stack(let id, _, _): return id
            }
        }
    }

    /// A section's books with stacks folded in: a stack of two or more of these books shows as
    /// one tile where its first book would be. A stack with one book here shows that book.
    static func sectionItems<T: BookcaseItem>(_ entries: [T], stackOf: [UUID: UUID], names: [UUID: String]) -> [SectionItem<T>] {
        var members: [UUID: [T]] = [:]
        for e in entries {
            if let s = stackOf[e.id], names[s] != nil { members[s, default: []].append(e) }
        }
        var items: [SectionItem<T>] = []
        var placed = Set<UUID>()
        for e in entries {
            guard let s = stackOf[e.id], let stack = members[s], stack.count >= 2, let name = names[s] else {
                items.append(.book(e))
                continue
            }
            if placed.insert(s).inserted { items.append(.stack(id: s, name: name, entries: stack)) }
        }
        return items
    }

    /// A name for a new stack: the series they share, else the author they share, else "Stack".
    /// The series every one of these books is in (by the Series sort's rules), or nil.
    /// Mirrors sharedSeries in src/domain/bookcase.ts.
    static func sharedSeries<T: BookcaseItem>(_ entries: [T]) -> String? {
        let placements = entries.map { SeriesShelf.placement($0.bookcaseSeries) }
        guard let first = placements.first, let firstPlacement = first,
              placements.allSatisfy({ $0?.key == firstPlacement.key }) else { return nil }
        let confirmed = placements.compactMap { $0 }.first { $0.confirmed }
        return confirmed?.name ?? firstPlacement.name
    }

    static func stackName<T: BookcaseItem>(_ entries: [T]) -> String {
        if let series = sharedSeries(entries) { return series }
        let authors = entries.map { $0.bookcaseAuthors.first?.trimmingCharacters(in: .whitespaces) }
        if let first = authors.first, let name = first, !name.isEmpty, authors.allSatisfy({ $0 == name }) { return name }
        return "Stack"
    }

    /// The Library section a book belongs to by status (finished books by year): stacks stay within one.
    static func librarySectionKey(status: String, finishedOn: String?) -> String {
        status == "finished" ? "finished-\(finishedOn.map { String($0.prefix(4)) } ?? "undated")" : status
    }
}
