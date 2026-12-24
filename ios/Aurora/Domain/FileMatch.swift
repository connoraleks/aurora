import Foundation

/// Which book in your library a file on this phone is, from what the file says about itself.
///
/// Two answers, for two questions. `entry(for:in:taken:)` is strict: a file that was just
/// opened from another app goes to that book without asking, so it has to be the only one it
/// could be. `looksLike` is loose: you chose this file for this book yourself, and it only
/// decides whether to check with you first.
enum FileMatch {
    /// The one book in the library this file surely is, or nil to let the reader pick.
    /// Comics always ask: "Saga #12" and "Saga #13" are too alike to guess.
    /// - Parameter taken: entries that already have a file of this kind on the phone.
    static func entry(for file: LocalBook, in entries: [ShelfEntry], taken: Set<UUID>) -> ShelfEntry? {
        guard !file.isComic else { return nil }
        let open = entries.filter { !taken.contains($0.id) && $0.book.comicKind == nil }
        if let isbn = file.isbn13 {
            let sameISBN = open.filter { $0.book.isbn13 == isbn }
            if let one = only(sameISBN) { return one }
        }
        return only(open.filter { sameBook(file, $0.book) })
    }

    /// One candidate, or the one being read now when there are several.
    private static func only(_ found: [ShelfEntry]) -> ShelfEntry? {
        if found.count == 1 { return found[0] }
        let reading = found.filter { $0.status == "reading" }
        return reading.count == 1 ? reading[0] : nil
    }

    private static func sameBook(_ file: LocalBook, _ book: ShelfEntry.Book) -> Bool {
        guard sharesAuthor(file.authors, book.authors) else { return false }
        if sameTitle(file.title, book.title) { return true }
        // The catalog keeps the subtitle apart; many files put it in the title.
        guard let subtitle = book.subtitle, !subtitle.isEmpty else { return false }
        return sameTitle(file.title, "\(book.title): \(subtitle)")
    }

    // MARK: - Titles

    /// The same title, subtitle and all. `TitleMatch.matches` drops whatever follows a colon,
    /// so to it every book of a series named "Mistborn: …" is one and the same.
    static func sameTitle(_ lhs: String, _ rhs: String) -> Bool {
        let a = titleKey(lhs), b = titleKey(rhs)
        guard !a.words.isEmpty, a.words == b.words else { return false }
        // "Saga (Fables, Book 1)" and "Saga (Fables, Book 2)" are two books.
        if let first = a.number, let second = b.number { return first == second }
        return true
    }

    struct TitleKey: Equatable {
        var words: String
        /// The book's number, when the title ends in its series: "(The Stormlight Archive, Book 1)".
        var number: String?
    }

    static func titleKey(_ title: String) -> TitleKey {
        var text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var number: String?
        // Notes in brackets at the end: "(Unabridged)", "[Movie Tie-In]", "(The Stormlight Archive, Book 1)".
        while let last = text.last, last == ")" || last == "]",
              let open = text.lastIndex(of: last == ")" ? "(" : "["), open > text.startIndex {
            let note = String(text[text.index(after: open)...].dropLast())
            if let series = seriesNumber(in: note) {
                number = number ?? series
            } else if !isEditionNote(note) {
                break
            }
            text = String(text[..<open]).trimmingCharacters(in: .whitespaces)
        }
        // A subtitle that says only what kind of book or edition it is: "Project Hail Mary: A Novel".
        if let colon = text.lastIndex(of: ":"), colon > text.startIndex,
           isEditionNote(String(text[text.index(after: colon)...])) {
            text = String(text[..<colon])
        }
        return TitleKey(words: plain(text), number: number)
    }

    /// "a novel", "unabridged", "deluxe edition", "10th anniversary edition"…
    private static func isEditionNote(_ note: String) -> Bool {
        let words = plain(note)
        if words.isEmpty { return true }
        if ["novel", "novella", "memoir", "thriller", "mystery", "romance", "unabridged", "unabridged audiobook", "audiobook",
            "ebook", "epub", "illustrated", "annotated", "revised", "movie tie in", "tv tie in"].contains(words) { return true }
        return words.hasSuffix(" edition")
    }

    /// The number out of "The Stormlight Archive, Book 1" or "Mistborn #2": a series with its
    /// name. "Volume 2" by itself is part of the title.
    private static func seriesNumber(in note: String) -> String? {
        let words = plain(note).split(separator: " ").map(String.init)
        guard let number = words.last(where: isNumber) else { return nil }
        let markers: Set<String> = ["book", "volume", "vol", "part", "no", "number", "of", "the", "a", "in", "series"]
        guard words.contains(where: { !isNumber($0) && !markers.contains($0) }) else { return nil }
        // "(2019 Penguin Classics)" has a number too, but not a place in a series.
        guard note.contains("#") || !markers.subtracting(["of", "the", "a", "in", "series"]).isDisjoint(with: words) else { return nil }
        return number
    }

    private static func isNumber(_ word: String) -> Bool { word.allSatisfy(\.isNumber) }

    /// Lowercase words only, with no leading article. A colon is a space here, not the end.
    static func plain(_ text: String) -> String {
        TitleMatch.normalize(text.replacingOccurrences(of: ":", with: " ").replacingOccurrences(of: "&", with: " and "))
    }

    // MARK: - Authors

    static func sharesAuthor(_ lhs: [String], _ rhs: [String]) -> Bool {
        !Set(lhs.flatMap(lastNames)).isDisjoint(with: rhs.flatMap(lastNames))
    }

    /// The last names in one author line: "Neil Gaiman & Terry Pratchett", "Sanderson, Brandon".
    static func lastNames(_ line: String) -> [String] {
        var people = line.replacingOccurrences(of: " and ", with: "&", options: .caseInsensitive)
        people = people.replacingOccurrences(of: ";", with: "&").replacingOccurrences(of: "/", with: "&")
        return people.split(separator: "&").compactMap { person in
            let last = person.split(separator: ",").first.map(String.init) ?? String(person)
            return plain(last).split(separator: " ").last.map(String.init)
        }
    }

    // MARK: - A file you chose for a book

    /// False when a file chosen for a book seems to be another one, so the page asks first.
    /// A file that says little about itself gets the benefit of the doubt.
    static func looksLike(_ file: LocalBook, title: String, subtitle: String? = nil, isbn13: String? = nil) -> Bool {
        if let isbn = file.isbn13, isbn == isbn13 { return true }
        let own = telling(file.title)
        guard !own.isEmpty else { return true }
        let short = telling(title)
        let full = telling([title, subtitle].compactMap { $0 }.joined(separator: " "))
        guard !short.isEmpty else { return true }
        let shared = own.intersection(full).count
        // More than half of the shorter title: "Harry Potter and the …" alone isn't enough.
        return Double(shared) > Double(min(own.count, short.count)) / 2
    }

    /// The words of a title that say which book it is.
    private static func telling(_ title: String) -> Set<String> {
        let filler: Set<String> = ["the", "a", "an", "and", "of", "in", "to", "for", "on", "at", "novel", "book", "volume", "vol", "edition", "unabridged"]
        return Set(plain(title).split(separator: " ").map(String.init)).subtracting(filler)
    }
}
