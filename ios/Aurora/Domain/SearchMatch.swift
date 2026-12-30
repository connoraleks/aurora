import Foundation

/// How far a search for a book has come.
enum BookSearchState { case idle, loading, done, failed }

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

    static let looking = "Searching\u{2026}"

    /// What a book search says under its results, or "" when the books speak for themselves. A
    /// search that failed says so even with books showing: they may not be all of them (searchSays
    /// on the website). `found` are what was looked for, `listed` those with anything else that fits
    /// and is listed above them, and `orElse` another way to get the book: "add it by hand below".
    static func says(_ state: BookSearchState, found: Int, listed: Int? = nil, orElse: String? = nil) -> String {
        let or = orElse.map { ", or \($0)" } ?? ""
        switch state {
        case .failed: return "Book search isn't responding. Try again in a moment\(or)."
        case .done: return (listed ?? found) == 0 ? "No books match. Try fewer words\(or)." : ""
        case .idle, .loading: return found == 0 ? looking : ""
        }
    }

    /// Your own books that fit what's typed, best first, or all of them before you type.
    static func own(_ query: String, in books: [SpaceBook]) -> [SpaceBook] {
        guard !words(query).isEmpty else { return books }
        return best(books, limit: books.count) { score(query, title: $0.title, others: $0.authors) }
    }

    /// Lowercase words with accents and apostrophes taken off: "Don't Panic!" -> ["dont", "panic"].
    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
            .filter { !$0.isEmpty }
    }

    /// `list` with neighbors joined where together they make one of `whole`: "spider", "man" become
    /// "spiderman" next to someone who typed that. Whole words only, so "theme" doesn't find "The Mexican".
    private static func joined(_ list: [String], to whole: [String]) -> [String] {
        var out: [String] = []
        var at = 0
        while at < list.count {
            let run = [3, 2].first { at + $0 <= list.count && whole.contains(list[at ..< at + $0].joined()) } ?? 1
            out.append(list[at ..< at + run].joined())
            at += run
        }
        return out
    }

    /// 4 = exactly the title, 3 = the title starts with it, 2 = every word starts a word of
    /// the title, 1 = every word starts a word somewhere (title, author, series), 0 = no match.
    /// Two words count as one when the other side writes them together: "spiderman" is
    /// "Spider-Man", and the other way around. A title's leading "The" or "A" needn't be typed:
    /// "hobbit" is The Hobbit.
    static func score(_ query: String, title: String, others: [String?] = []) -> Int {
        let typed = words(query)
        guard !typed.isEmpty else { return 0 }
        let t = joined(words(title), to: typed)
        let rest = joined(others.compactMap { $0 }.flatMap(words), to: typed)
        let q = joined(typed, to: t + rest)
        let joinedQ = q.joined(separator: " ")
        var names = [t.joined(separator: " ")]
        if t.count > 1, ["the", "a", "an"].contains(t[0]) { names.append(t.dropFirst().joined(separator: " ")) }
        if names.contains(joinedQ) { return 4 }
        if names.contains(where: { $0.hasPrefix(joinedQ) }) { return 3 }
        func fits(_ list: [String]) -> Bool { q.allSatisfy { part in list.contains { $0.hasPrefix(part) } } }
        if fits(t) { return 2 }
        return fits(t + rest) ? 1 : 0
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

    /// One author, however the name is punctuated or accented: "J.R.R. Tolkien" and
    /// "j r r tolkien" (authorKey on the website).
    static func authorKey(_ name: String) -> String { words(name).joined(separator: " ") }

    /// How well what you typed fits an author's name, 0 when it doesn't. Same rule as the rest
    /// of Search, plus initials typed together: "jk rowling" finds J. K. Rowling (authorMatch
    /// on the website).
    static func authorScore(_ query: String, name: String) -> Int {
        let points = score(query, title: name)
        if points > 0 { return points }
        let q = words(query).joined()
        return q.count >= 2 && words(name).joined().hasPrefix(q) ? 1 : 0
    }

    /// The first authors of your own books that fit what you typed, each with how many of those
    /// books you have: best match first, then most books (libraryAuthors on the website).
    static func libraryAuthors(_ query: String, in entries: [ShelfEntry], limit: Int = 12) -> [LibraryAuthor] {
        var order: [String] = []
        var found: [String: LibraryAuthor] = [:]
        for entry in entries {
            guard let name = entry.book.authors.first?.trimmingCharacters(in: .whitespacesAndNewlines) else { continue }
            let key = authorKey(name)
            guard !key.isEmpty else { continue }
            if found[key] == nil {
                order.append(key)
                found[key] = LibraryAuthor(name: name, count: 0)
            }
            found[key]?.count += 1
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

/// What Search can narrow to (SEARCH_SCOPES on the website). `all` is Top Results: the best of
/// every kind in one list.
enum SearchScope: String, CaseIterable, Identifiable {
    case all, books, series, comics, authors, people, clubs
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "Top Results"
        case .books: "Books"
        case .series: "Series"
        case .comics: "Comics"
        case .authors: "Authors"
        case .people: "People"
        case .clubs: "Clubs"
        }
    }
}
