import Foundation

/// Whether a player screenshot names a book: its title, as Vision read it off the cover or the
/// wide layout's own line. Covers are read badly ("MaNGIRL", "DARK / MATT TER") but the author's
/// name almost never is (27 pictures on a Mac, 2027-01-01), so anything short of a clear title
/// counts only beside its author.
enum TitleOnScreen {
    static func names(title: String, authors: [String], series: String?, in text: String) -> Bool {
        // A book named like its series ("Dungeon Crawler Carl") is on every cover of the series.
        if let series, squash(series).contains(squash(main(title))) { return false }
        let pieces = text.components(separatedBy: CharacterSet(charactersIn: "\n\t"))
            .filter { clock.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) == nil }
        let author = hasAuthor(authors, in: pieces)
        let lines = titleLines(pieces, title: title)
        let screen = Letters(lines)

        for (name, isWhole) in [(title, true), (main(title), main(title) == title)] {
            let words = Self.words(name)
            let letters = words.joined()
            guard !letters.isEmpty else { continue }
            let clear = isWhole && words.count > 1 && letters.count >= 8
            if clear || author, screen.contains(letters) || inParts(letters, lines) { return true }
            if author, screen.nearly(letters, within: misreadings(letters.count)) { return true }
        }
        return false
    }

    /// How many letters of a title may be misread, missing or extra.
    private static func misreadings(_ length: Int) -> Int {
        switch length {
        case ..<6: 0
        case ..<9: 1
        default: length * 3 / 10
        }
    }

    // MARK: - The screen

    /// The status bar's time and battery, which can stand between two lines of a title.
    private static let clock = try! NSRegularExpression(pattern: #"^\W*(?:\d{1,2}:\d{2}(?::\d{2})?|\d{1,3})\W*$"#)
    /// Words that name another book of the series, or one the author is known for.
    private static let aboutAnotherBook = try! NSRegularExpression(
        pattern: #"\b(?:trilogy|series|saga|cycle|chronicles|sequel|author of|creator of|an? .+ novel|book (?:\d+|[ivx]+|one|two|three|four|five|six|seven|eight|nine|ten))\b"#,
        options: [.caseInsensitive])
    private static let goesOn = try! NSRegularExpression(pattern: #"\b(?:of|to|of the|to the)\W*$"#, options: [.caseInsensitive])

    /// The lines that can hold this book's title: not "Book II of the / Red Rising Trilogy", nor
    /// "Author of / The Martian".
    private static func titleLines(_ pieces: [String], title: String) -> [String] {
        let own = squash(title)
        var kept: [String] = []
        var skipsNext = false
        for piece in pieces {
            let range = NSRange(piece.startIndex..., in: piece)
            if skipsNext { skipsNext = false; continue }
            if aboutAnotherBook.firstMatch(in: piece, range: range) != nil, !own.contains(squash(piece)) {
                skipsNext = goesOn.firstMatch(in: piece, range: range) != nil
                continue
            }
            kept.append(piece)
        }
        return kept
    }

    /// A title in the wide layout stands on rows of its own beside the cover's:
    /// `MATT DINNIMAN⇥The Eye of the`, `NARRATED BY`, `JEFF HAYS⇥WITH⇥Bedlam Bride`.
    private static func inParts(_ title: String, _ lines: [String]) -> Bool {
        var rest = title[...]
        for line in lines.map(squash) where !line.isEmpty && rest.hasPrefix(line) { rest = rest.dropFirst(line.count) }
        return rest.isEmpty
    }

    private static func hasAuthor(_ authors: [String], in pieces: [String]) -> Bool {
        let seen = Set(pieces.flatMap(words))
        return authors.contains { author in
            let names = words(author).filter { !["jr", "sr", "ii", "iii", "phd", "md"].contains($0) }
            guard let last = names.last, last.count >= 3 else { return false }
            return seen.contains(last)
        }
    }

    // MARK: - Letters

    /// "Sapiens" of "Sapiens: A Brief History of Humankind".
    private static func main(_ title: String) -> String {
        let head = title.split(whereSeparator: { $0 == ":" || $0 == "(" }).first.map(String.init) ?? title
        return head.trimmingCharacters(in: .whitespaces)
    }

    private static func words(_ text: String) -> [String] {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")).lowercased()
            .filter { $0 != "'" && $0 != "’" }
        return plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func squash(_ text: String) -> String { words(text).joined() }

    /// The screen's words run together, with where each begins and ends, so a title split over
    /// lines or read without its spaces is found, and "Stand" in "Standard" is not.
    private struct Letters {
        private var all: [Character] = []
        private var starts: Set<Int> = []
        private var ends: Set<Int> = []

        init(_ pieces: [String]) {
            for word in pieces.flatMap(TitleOnScreen.words) {
                starts.insert(all.count)
                all += Array(word)
                ends.insert(all.count)
            }
        }

        func contains(_ title: String) -> Bool { nearly(title, within: 0) }

        /// Whether some run of whole words differs from the title by at most `limit` letters.
        func nearly(_ title: String, within limit: Int) -> Bool {
            let title = Array(title)
            guard !title.isEmpty else { return false }
            let far = title.count + limit + 1
            for start in starts {
                // Edit distance from the title to the letters after `start`, one letter at a time.
                var row = Array(0 ... title.count)
                for i in start ..< min(all.count, start + title.count + limit) {
                    var next = [row[0] + 1]
                    for j in title.indices {
                        next.append(Swift.min(next[j] + 1, row[j + 1] + 1, row[j] + (title[j] == all[i] ? 0 : 1)))
                    }
                    row = next
                    if ends.contains(i + 1), (row.last ?? far) <= limit { return true }
                    if (row.min() ?? 0) > limit { break }
                }
            }
            return false
        }
    }
}
