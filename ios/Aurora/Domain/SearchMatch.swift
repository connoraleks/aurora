import Foundation

/// The Search tab's local half: matching your own library and clubs as you type, with no
/// trip to a catalog. Mirrors src/domain/search.ts (SearchMatchTests checks the same cases
/// as search.test.ts).
///
/// A thing matches when every word you typed starts a word of its title, author, series or
/// name, so "doc sle" finds Doctor Sleep and "king" finds Stephen King, while "ing" finds
/// neither. Accents and punctuation don't count.
enum SearchMatch {
    /// Searches need two letters (the catalogs reject one).
    static let minQuery = 2
    /// Looking authors and comics up outside your library waits for a third letter.
    static let minLookup = 3

    /// Lowercase words with accents and apostrophes taken off: "Don't Panic!" -> ["dont", "panic"].
    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
            .filter { !$0.isEmpty }
    }

    /// 4 = exactly the title, 3 = the title starts with it, 2 = every word starts a word of
    /// the title, 1 = every word starts a word somewhere (title, author, series), 0 = no match.
    static func score(_ query: String, title: String, others: [String?] = []) -> Int {
        let q = words(query)
        guard !q.isEmpty else { return 0 }
        let t = words(title)
        let joinedQ = q.joined(separator: " ")
        let joinedT = t.joined(separator: " ")
        if joinedT == joinedQ { return 4 }
        if joinedT.hasPrefix(joinedQ) { return 3 }
        func fits(_ list: [String]) -> Bool { q.allSatisfy { part in list.contains { $0.hasPrefix(part) } } }
        if fits(t) { return 2 }
        return fits(t + others.compactMap { $0 }.flatMap(words)) ? 1 : 0
    }

    /// The best `limit` matches, best first; ties keep the order they came in.
    static func best<T>(_ items: [T], limit: Int, score: (T) -> Int) -> [T] {
        // In steps with the types spelled out: as one chain the compiler gives up on it.
        typealias Scored = (offset: Int, item: T, score: Int)
        var scored: [Scored] = []
        for (offset, item) in items.enumerated() {
            let points = score(item)
            if points > 0 { scored.append((offset: offset, item: item, score: points)) }
        }
        scored.sort { (a: Scored, b: Scored) -> Bool in
            a.score == b.score ? a.offset < b.offset : a.score > b.score
        }
        return scored.prefix(limit).map { $0.item }
    }

    /// Your own books that fit what you typed (title, authors, series).
    static func library(_ query: String, in entries: [ShelfEntry], limit: Int = 20) -> [ShelfEntry] {
        best(entries, limit: limit) { e in
            score(query, title: e.book.title, others: e.book.authors + [e.seriesName ?? e.book.seriesName])
        }
    }

    /// One book, however two lists spell it: its title and first author as plain words
    /// (bookKey on the website).
    static func bookKey(title: String, author: String?) -> String {
        words(title).joined(separator: " ") + "|" + words(author ?? "").joined(separator: " ")
    }

    /// Catalog results without the ones already listed above them under "In your library":
    /// a result on your shelf that matches a library row by title and first author
    /// (withoutShown on the website).
    static func withoutShown(_ results: [BookCandidate], shown: Set<String>) -> [BookCandidate] {
        results.filter { result in
            !(result.shelf != nil && shown.contains(bookKey(title: result.title, author: result.authors.first)))
        }
    }

    /// One author, however they're spelled: "R. J. Okafor", "R.J. Okafor" and "RJ Okafor",
    /// "Brontë" and "Bronte" (authorKey on the website).
    static func authorKey(_ name: String) -> String { initialsTogether(name) }

    /// A name as plain words with initials in a row run together: "J. K. Rowling" -> "jk rowling".
    private static func initialsTogether(_ name: String) -> String {
        var list: [String] = []
        var afterInitial = false
        for word in words(name) {
            let initial = word.count == 1
            if initial && afterInitial { list[list.count - 1] += word } else { list.append(word) }
            afterInitial = initial
        }
        return list.joined(separator: " ")
    }

    /// How well a name fits what you typed, with initials typed together or apart: "jk rowling"
    /// and "j k rowling" both find J.K. Rowling (authorMatch on the website).
    static func authorScore(_ query: String, name: String) -> Int {
        max(score(query, title: name), score(initialsTogether(query), title: initialsTogether(name)))
    }

    /// The authors of your own books that fit what you typed, each with how many of your books
    /// are theirs: best match first, then most books.
    static func libraryAuthors(_ query: String, in entries: [ShelfEntry], limit: Int = 12) -> [LibraryAuthor] {
        var order: [String] = []
        var found: [String: LibraryAuthor] = [:]
        for entry in entries {
            var counted = Set<String>()
            for name in entry.book.authors {
                let key = authorKey(name)
                guard !key.isEmpty, counted.insert(key).inserted else { continue }
                if found[key] == nil {
                    order.append(key)
                    found[key] = LibraryAuthor(name: name, count: 0)
                }
                found[key]?.count += 1
            }
        }
        let byCount = order.compactMap { found[$0] }.enumerated()
            .sorted { $0.element.count == $1.element.count ? $0.offset < $1.offset : $0.element.count > $1.element.count }
            .map(\.element)
        return best(byCount, limit: limit) { authorScore(query, name: $0.name) }
    }

    /// Search's Authors list: yours first (with the photo and years the catalog knows), then
    /// the catalog's that aren't already there.
    static func authors(library: [LibraryAuthor], catalog: [AuthorSummary]) -> [AuthorMatch] {
        var known: [String: AuthorSummary] = [:]
        for author in catalog {
            let key = authorKey(author.name)
            if known[key] == nil { known[key] = author }
        }
        var seen = Set<String>()
        var list: [AuthorMatch] = []
        for author in library where seen.insert(authorKey(author.name)).inserted {
            list.append(AuthorMatch(name: author.name, inLibrary: author.count, catalog: known[authorKey(author.name)]))
        }
        for author in catalog where seen.insert(authorKey(author.name)).inserted {
            list.append(AuthorMatch(name: author.name, inLibrary: 0, catalog: author))
        }
        return list
    }

    /// Your books by this author, in shelf order.
    static func books(by name: String, in entries: [ShelfEntry]) -> [ShelfEntry] {
        let key = authorKey(name)
        guard !key.isEmpty else { return [] }
        return entries.filter { $0.book.authors.contains { authorKey($0) == key } }
    }

    /// Your clubs (clubs are private, so only the ones you're in).
    static func clubs(_ query: String, in clubs: [ClubSummary], limit: Int = 10) -> [ClubSummary] {
        best(clubs, limit: limit) { score(query, title: $0.name, others: [$0.description]) }
    }

    /// Recent searches kept on this phone, newest first, without repeats (case ignored).
    static func remember(_ query: String, in recent: [String], keep: Int = 8) -> [String] {
        let q = String(query.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(100))
        guard q.count >= minQuery else { return recent }
        return Array(([q] + recent.filter { $0.lowercased() != q.lowercased() }).prefix(keep))
    }

    /// How a library result says where the book sits (LIBRARY_STATUS_LABELS on the website).
    static func statusLabel(_ status: String) -> String? {
        switch status {
        case "reading": "Reading now"
        case "want_to_read": "Want to read"
        case "finished": "Read"
        case "did_not_finish": "Didn't finish"
        default: nil
        }
    }
}

/// An author of books on your shelf.
struct LibraryAuthor: Equatable {
    let name: String
    var count: Int
}

/// One line of Search's Authors list.
struct AuthorMatch: Identifiable, Equatable {
    let name: String
    /// How many of your books are theirs.
    let inLibrary: Int
    let catalog: AuthorSummary?

    var id: String { SearchMatch.authorKey(name) }

    /// "1835–1910 · 3 books in your library", or "1975– · Wrote White Teeth".
    var facts: String {
        var parts: [String] = []
        if let years = catalog?.years, !years.isEmpty { parts.append(years) }
        if inLibrary > 0 {
            parts.append(inLibrary == 1 ? "1 book in your library" : "\(inLibrary) books in your library")
        } else if let work = catalog?.topWork, !work.isEmpty {
            parts.append("Wrote \(work)")
        }
        return parts.joined(separator: " · ")
    }

    var route: AuthorRoute {
        AuthorRoute(name: name, openLibraryKey: catalog?.openLibraryKey, years: catalog?.years, photoUrl: catalog?.photoUrl)
    }
}

/// What the Search tab can narrow to (SEARCH_SCOPES on the website). All shows a few of each.
enum SearchScope: String, CaseIterable, Identifiable {
    case all, books, authors, comics, people, clubs
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .books: "Books"
        case .authors: "Authors"
        case .comics: "Comics"
        case .people: "People"
        case .clubs: "Clubs"
        }
    }
}
