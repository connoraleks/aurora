import Foundation

/// Where a passage's words are in this copy of the book.
struct PassagePlace: Equatable {
    var chapter: Int
    /// UTF-16 in the chapter's text, like every position in the reader.
    var offset: Int
    var length: Int
}

/// A chapter to look in: its words, and where it starts and ends in the book.
struct PassageChapter {
    let index: Int
    let words: [SpokenWord]
    /// How long its text is (UTF-16).
    let length: Int
    let from: Double
    let to: Double

    func percent(at offset: Int) -> Double {
        from + (to - from) * Double(min(max(0, offset), length)) / Double(max(1, length))
    }
}

/// Finds the words a clubmate marked in the reader's own copy. Copies differ in quote marks,
/// dashes, hyphenation and drop caps, so letters and digits are compared and nothing else; and
/// in how far in a line is, so the match nearest the clubmate's percent wins.
enum PassageFinder {
    /// How far from the clubmate's percent the same words may be: front matter and notes move
    /// a line this much between copies.
    static let reach = 4.0
    /// Enough words at each end to place a passage whose middle differs (a corrected typo).
    private static let ends = 5

    static func find(quote: String, near percent: Double, in chapters: [PassageChapter]) -> PassagePlace? {
        let wanted = SpokenText.words(in: quote).map(\.key)
        guard !wanted.isEmpty else { return nil }
        let letters = Array(wanted.joined().utf8)
        var best: (away: Double, place: PassagePlace)?
        func offer(_ chapter: PassageChapter, _ first: SpokenWord, _ last: SpokenWord) {
            let end = last.offset + last.length
            let away = abs(chapter.percent(at: end) - percent)
            guard away <= reach, away < best?.away ?? .infinity else { return }
            best = (away, PassagePlace(chapter: chapter.index, offset: first.offset, length: end - first.offset))
        }
        for chapter in chapters where overlaps(chapter, percent) {
            for start in chapter.words.indices {
                if let end = match(letters, in: chapter.words, from: start) { offer(chapter, chapter.words[start], chapter.words[end]) }
            }
        }
        if let best { return best.place }

        // Not word for word: the first and last few words, about as far apart.
        guard wanted.count >= ends * 2 else { return nil }
        let head = Array(wanted.prefix(ends).joined().utf8), tail = Array(wanted.suffix(ends).joined().utf8)
        for chapter in chapters where overlaps(chapter, percent) {
            var heads: [Int] = []
            for i in chapter.words.indices {
                if match(head, in: chapter.words, from: i) != nil { heads.append(i) }
                guard !heads.isEmpty, let end = match(tail, in: chapter.words, from: i) else { continue }
                // The nearest start before it that leaves about the right number of words.
                if let from = heads.last(where: { Double(end - $0 + 1) >= Double(wanted.count) * 0.7 }),
                   Double(end - from + 1) <= Double(wanted.count) * 1.4 {
                    offer(chapter, chapter.words[from], chapter.words[end])
                }
            }
        }
        return best?.place
    }

    private static func overlaps(_ chapter: PassageChapter, _ percent: Double) -> Bool {
        chapter.from <= percent + reach && chapter.to >= percent - reach
    }

    /// The last word of a run starting at `start` that spells `letters`, however its words are
    /// split. The run may end inside a word, where the clubmate's own selection did.
    private static func match(_ letters: [UInt8], in words: [SpokenWord], from start: Int) -> Int? {
        var at = 0
        var i = start
        while i < words.count {
            for unit in words[i].key.utf8 {
                guard letters[at] == unit else { return nil }
                at += 1
                if at == letters.count { return i }
            }
            i += 1
        }
        return nil
    }
}
