import Foundation

/// Search's "Top Results": the best of every kind (your books, the catalog's, series, comics,
/// authors, people, clubs, pages of the app) in one list, so nobody has to say first what they're
/// looking for. Mirrors src/domain/top-results.ts; the tests on both sides check the same cases.
enum TopResults {
    /// The kinds, in the order they stand when they fit equally well.
    enum Kind: Int, CaseIterable {
        case library, series, book, author, comic, club, person, place

        /// How many of a kind the list takes: its own category has the rest.
        var most: Int {
            switch self {
            case .library: 5
            case .book: 8
            case .series, .author, .comic, .club, .person: 3
            case .place: 2
            }
        }
    }

    struct Entry<Item> {
        let item: Item
        /// How well it fits: see `SearchMatch.score`.
        let score: Int
        /// Yours already: your book, your club, a friend. Goes before a stranger that fits as well.
        var own = false
    }

    struct Group<Item> {
        let kind: Kind
        /// Best first, as its own search ranks them.
        let entries: [Entry<Item>]
    }

    /// One list out of the groups. Each kind's best match leads, best fit first, so a glance shows
    /// everything the words could mean; a kind that only fits by the way (an author's books, when
    /// you typed their name) waits. After those comes the rest, always the kind whose next one fits
    /// best. Within a kind the order it came in stays.
    static func list<Item>(_ groups: [Group<Item>]) -> [Item] {
        var lines = groups.filter { !$0.entries.isEmpty }
            .map { (kind: $0.kind, entries: Array($0.entries.prefix($0.kind.most))) }
            .sorted { $0.kind.rawValue < $1.kind.rawValue }

        /// Whether line `a`'s next one goes before line `b`'s.
        func goesBefore(_ a: Int, _ b: Int) -> Bool {
            let (x, y) = (lines[a].entries[0], lines[b].entries[0])
            if x.score != y.score { return x.score > y.score }
            if x.own != y.own { return x.own }
            return lines[a].kind.rawValue < lines[b].kind.rawValue
        }

        var list: [Item] = []
        for at in lines.indices.filter({ lines[$0].entries[0].score >= 2 }).sorted(by: goesBefore) {
            list.append(lines[at].entries[0].item)
        }
        for at in lines.indices where lines[at].entries[0].score >= 2 { lines[at].entries.removeFirst() }
        lines.removeAll { $0.entries.isEmpty }
        while let next = lines.indices.min(by: goesBefore) {
            list.append(lines[next].entries.removeFirst().item)
            if lines[next].entries.isEmpty { lines.remove(at: next) }
        }
        return list
    }

    /// A thing the catalog or the server found: what it found it by may not be in the title, but it fits.
    static func foundScore(_ query: String, title: String, others: [String?] = []) -> Int {
        max(1, SearchMatch.score(query, title: title, others: others))
    }

    /// Fewer readers than this, and an author the catalog found is probably a namesake of what you meant.
    private static let knownReads = 500

    /// How well an author fits. Their last name alone is how people ask for an author, so it counts
    /// as much as the start of a title. One hardly anybody reads waits behind everything else,
    /// unless you have their books or typed their whole name.
    static func authorScore(_ query: String, name: String, inLibrary: Int, reads: Int?) -> Int {
        let fit = max(1, SearchMatch.authorScore(query, name: name))
        let typed = SearchMatch.words(query)
        let words = SearchMatch.words(name)
        let isLastName = words.count > typed.count && Array(words.suffix(typed.count)) == typed
        let score = isLastName ? max(3, fit) : fit
        if inLibrary > 0 || (reads ?? 0) >= knownReads { return score }
        return score == 4 && typed.count > 1 ? score : 1
    }

    /// Someone on Book Worms, by their name or their @username.
    static func personScore(_ query: String, name: String, username: String) -> Int {
        let bare = query.trimmingCharacters(in: .whitespaces)
        let handle = bare.hasPrefix("@") ? String(bare.dropFirst()) : bare
        return max(foundScore(query, title: name), SearchMatch.score(handle, title: username))
    }

    /// The author to add when you typed a book's or a series' title: "dune" also offers Frank
    /// Herbert. Nil when an author already fits what you typed, or nothing's title starts with it.
    /// `titles` are the best of your books, the catalog's and the series.
    static func authorOfTop(fits: [Int], titles: [(score: Int, author: String?)]) -> String? {
        guard !fits.contains(where: { $0 >= 2 }) else { return nil }
        var best: (score: Int, author: String)?
        for title in titles where title.score >= 3 {
            guard let author = title.author?.trimmingCharacters(in: .whitespaces), !author.isEmpty else { continue }
            if title.score > best?.score ?? 0 { best = (title.score, author) }
        }
        return best?.author
    }

    /// The authors with that one put first, once.
    static func with(authorOfTop name: String?, in authors: [Entry<AuthorMatch>], make: (String) -> AuthorMatch) -> [Entry<AuthorMatch>] {
        guard let name else { return authors }
        let key = SearchMatch.authorKey(name)
        let known = authors.first { SearchMatch.authorKey($0.item.name) == key }
        let first = Entry(item: known?.item ?? make(name), score: 2, own: known?.own ?? false)
        return [first] + authors.filter { SearchMatch.authorKey($0.item.name) != key }
    }
}
