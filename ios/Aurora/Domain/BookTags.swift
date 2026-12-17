import Foundation

/// Personal book tags: your own short labels on a copy in your library ("comfort read",
/// "borrowed from Mom", "beach"). They are private, only you see them. A copy holds up to 10
/// tags of up to 24 characters; the same words in other capitals are the same tag. You add
/// and remove them on the book's page, and the Library can show only the books with one tag.
/// Stored in book_tags (the database checks the same rules). Mirrors src/domain/book-tags.ts.
enum BookTags {
    static let tagMax = 24
    static let perBook = 10

    /// A tag as it's stored: one line, commas dropped, runs of spaces made one, trimmed, at
    /// most 24 characters, counted the way the database counts them.
    static func clean(_ text: String) -> String {
        let line = text.replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: line.unicodeScalars.prefix(tagMax))
        var cut = String(kept)
        while cut.last?.isWhitespace == true { cut.removeLast() }
        return cut
    }

    /// Whether what's typed, once tidied, is longer than a tag can be. The box shows a note
    /// instead of cutting the text under the reader's fingers.
    static func tooLong(_ text: String) -> Bool {
        text.replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .unicodeScalars.count > tagMax
    }
    static let tooLongNote = "A tag can be up to \(tagMax) characters."

    /// The key two spellings of one tag share ("Beach" and "beach").
    static func key(_ tag: String) -> String { clean(tag).lowercased() }

    /// Why a tag can't go on a book, in words to show, or nil when it can. `onBook` are the tags it has.
    static func problem(_ typed: String, onBook: [String]) -> String? {
        let tag = clean(typed)
        if tag.isEmpty { return "Type a tag first." }
        if onBook.contains(where: { key($0) == key(tag) }) { return "This book already has that tag." }
        if onBook.count >= perBook { return "A book can have up to \(perBook) tags." }
        return nil
    }

    /// One of your tags, with how many books carry it.
    struct Count: Equatable, Identifiable {
        let tag: String
        let books: Int
        var id: String { BookTags.key(tag) }
    }

    /// Your tags: each copy's own, and every tag you use.
    struct Index: Equatable {
        /// Each copy's tags (by shelf entry id), in the order they were added.
        let byEntry: [UUID: [String]]
        /// Every tag you use, most used first, then A to Z. Spellings that differ only in
        /// capitals count as one tag, shown the way most books spell it.
        let all: [Count]

        static let empty = Index(byEntry: [:])

        init(byEntry: [UUID: [String]]) {
            var kept: [UUID: [String]] = [:]
            var counts: [String: [String: Int]] = [:]
            for (entryId, value) in byEntry {
                let tags = value.map(BookTags.clean).filter { !$0.isEmpty }
                if tags.isEmpty { continue }
                kept[entryId] = tags
                for tag in tags { counts[BookTags.key(tag), default: [:]][tag, default: 0] += 1 }
            }
            self.byEntry = kept
            all = counts.values.map { spellings -> Count in
                // A tie goes to the spelling that sorts first ("beach" before "Beach"), as on the website.
                let ranked = spellings.sorted {
                    $0.value != $1.value ? $0.value > $1.value : $0.key.compare($1.key, locale: Locale(identifier: "en")) == .orderedAscending
                }
                return Count(tag: ranked[0].key, books: ranked.reduce(0) { $0 + $1.value })
            }
            .sorted { a, b in
                if a.books != b.books { return a.books > b.books }
                let order = a.tag.compare(b.tag, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
                return order != .orderedSame ? order == .orderedAscending : a.tag < b.tag
            }
        }

        /// What my_book_tags() answers: { copy id: [tags] }.
        init(raw: [String: [String]]) {
            var byEntry: [UUID: [String]] = [:]
            for (id, tags) in raw {
                if let entryId = UUID(uuidString: id) { byEntry[entryId] = tags }
            }
            self.init(byEntry: byEntry)
        }

        func tags(on entryId: UUID) -> [String] { byEntry[entryId] ?? [] }

        /// With a copy's tags replaced (shown ahead of the save).
        func setting(_ tags: [String], on entryId: UUID) -> Index {
            var next = byEntry
            next[entryId] = tags
            return Index(byEntry: next)
        }
    }

    /// The spelling you already use for a tag, so "beach" typed on a second book joins "Beach".
    static func knownSpelling(_ all: [Count], _ typed: String) -> String {
        let tag = clean(typed)
        return all.first { key($0.tag) == key(tag) }?.tag ?? tag
    }

    /// Tags of yours this book doesn't have yet, to add with one tap; narrowed by what's typed.
    static func suggestions(_ all: [Count], onBook: [String], typed: String = "", limit: Int = 8) -> [String] {
        let has = Set(onBook.map(key))
        let start = key(typed)
        return all
            .filter { !has.contains(key($0.tag)) && (start.isEmpty || key($0.tag).contains(start)) }
            .prefix(limit)
            .map(\.tag)
    }

    /// One of your tags in your spelling (a Library link's tag), or nil.
    static func known(_ value: String?, in all: [Count]) -> String? {
        guard let value, !clean(value).isEmpty else { return nil }
        return all.first { key($0.tag) == key(value) }?.tag
    }

    /// Only the copies that carry the tag (nil = every copy).
    static func filter<T>(_ entries: [T], index: Index, tag: String?, id: (T) -> UUID) -> [T] {
        guard let tag else { return entries }
        let wanted = key(tag)
        return entries.filter { index.tags(on: id($0)).contains { key($0) == wanted } }
    }

    /// The Tags row's short answer on a book's page: "comfort read, beach", or an invitation.
    static func line(_ tags: [String]) -> String {
        tags.isEmpty ? "Add a tag" : tags.joined(separator: ", ")
    }
}
