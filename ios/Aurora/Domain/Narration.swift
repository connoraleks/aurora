import Foundation

// Reading a book here while its audiobook plays in another app (Audible). Two ways to know
// where the narration is: hearing it and finding the words in the book's text
// (`NarrationMatcher`), or starting from the line the reader taps and counting on from there
// (`NarrationClock`). All of it is plain text and arithmetic; the reader's part is in
// Reader/ReadAlong.

// MARK: - Words

/// One word as it is matched: folded so that how it's printed doesn't matter.
struct SpokenWord: Equatable {
    var key: String
    /// Where it is in the text it came from (UTF-16, like every position in the reader).
    var offset: Int
    var length: Int
    /// The last of its paragraph.
    var endsParagraph = false
    /// A full stop, or something like it, comes before the next word.
    var endsSentence = false
    /// The first or the last word of what somebody says out loud.
    var opensQuote = false
    var closesQuote = false
}

enum SpokenText {
    /// The words of a text as speech would have them: no case, accents or punctuation,
    /// "don't" and "don’t" the same, "well-known" as two words and "21" as "twenty one".
    static func words(in text: String) -> [SpokenWord] {
        let units = Array(text.utf16)
        return words(in: units[...])
    }

    /// The words of a chapter, a paragraph at a time: canonical text runs paragraphs together
    /// ("Chapter One" and "It was late" can meet as "OneIt"), and holds hidden text and
    /// footnotes that no paragraph shows.
    static func words(in text: String, paragraphs: [NSRange]) -> [SpokenWord] {
        let units = Array(text.utf16)
        return paragraphs.flatMap { paragraph -> [SpokenWord] in
            let range = (paragraph.location ..< paragraph.location + paragraph.length).clamped(to: units.indices)
            var words = words(in: units[range])
            if !words.isEmpty { words[words.count - 1].endsParagraph = true }
            return words
        }
    }

    private static func words(in units: ArraySlice<UInt16>) -> [SpokenWord] {
        var words: [SpokenWord] = []
        words.reserveCapacity(units.count / 5)
        var start: Int?
        // Which marks this paragraph quotes with: a quote inside a quote uses the other kind.
        var marks: QuoteMark?
        var opens = false

        func close(at end: Int) {
            guard let from = start else { return }
            start = nil
            let key = fold(units[from ..< end])
            guard !key.isEmpty else { return }
            for part in spelledOut(key) {
                words.append(SpokenWord(key: part, offset: from, length: end - from, opensQuote: opens))
                opens = false
            }
        }

        /// Notes what's printed between two words.
        func note(_ i: Int) {
            if isStop(units[i]) {
                if let last = words.last, last.key.count > 1, !titles.contains(last.key) { words[words.count - 1].endsSentence = true }
            } else if let (mark, isOpening) = quoteMark(units, at: i), marks == nil && isOpening || marks == mark {
                marks = mark
                opens = isOpening
                if !isOpening, !words.isEmpty { words[words.count - 1].closesQuote = true }
            }
        }

        for i in units.indices {
            if isWordUnit(units[i]) {
                if start == nil { start = i }
            } else if start != nil, isApostrophe(units[i]), i + 1 < units.endIndex, isWordUnit(units[i + 1]) {
                // Inside a word: "don't". It's dropped when the word is folded.
            } else {
                close(at: i)
                note(i)
            }
        }
        close(at: units.endIndex)
        return words
    }

    private enum QuoteMark { case double, single, angled }

    /// Words with a full stop that ends no sentence, besides initials.
    private static let titles: Set<String> = ["mr", "mrs", "ms", "dr", "st", "prof", "capt", "col", "rev"]

    private static func isStop(_ unit: UInt16) -> Bool {
        unit == 0x2E || unit == 0x21 || unit == 0x3F || unit == 0x2026
    }

    /// The quotation mark here, and whether it opens a quote. A straight one, or one that
    /// is an apostrophe too, goes by what's next to it.
    private static func quoteMark(_ units: ArraySlice<UInt16>, at i: Int) -> (QuoteMark, isOpening: Bool)? {
        let before = i > units.startIndex ? units[i - 1] : 0x20
        let isAfterText = before != 0x20 && before != 0xA0 && before != 0x0A && before != 0x09 && !isDash(before)
        let isBeforeText = i + 1 < units.endIndex && units[i + 1] != 0x20 && units[i + 1] != 0xA0 && units[i + 1] != 0x0A
        switch units[i] {
        case 0x201C: return (.double, true)
        case 0x201D: return (.double, false)
        case 0xAB: return (.angled, true)
        case 0xBB: return (.angled, false)
        case 0x22: return (.double, isBeforeText && !isAfterText)
        case 0x2018: return (.single, true)
        case 0x2019, 0x27:
            // "the boys’ room", "’tis": no quote.
            if isAfterText, !isWordUnit(before) { return (.single, false) }
            return units[i] == 0x27 && isBeforeText && !isAfterText ? (.single, true) : nil
        default: return nil
        }
    }

    private static func isDash(_ unit: UInt16) -> Bool { unit == 0x2D || unit == 0x2013 || unit == 0x2014 }

    /// Words that tell who is talking: "he said". Not what people do as well ("She laughed.").
    private static let sayings: Set<String> = [
        "said", "says", "say", "asked", "asks", "ask", "replied", "replies", "answered", "answers", "cried", "cries", "whispered", "whispers",
        "muttered", "mutters", "shouted", "shouts", "called", "calls", "exclaimed", "murmured", "murmurs", "yelled", "yells", "told", "tells",
        "added", "adds", "continued", "continues", "repeated", "repeats", "began", "begins", "explained", "explains", "demanded", "demands",
        "observed", "remarked", "remarks", "returned", "responded", "responds", "agreed", "agrees", "insisted", "insists", "snapped", "snaps",
        "growled", "growls", "hissed", "wondered", "suggested", "suggests", "admitted",
        "admits", "announced", "announces", "declared", "warned", "warns", "protested", "pleaded", "begged", "screamed", "screams", "roared",
        "groaned", "moaned", "mumbled", "grumbled", "stammered", "interrupted", "thought", "thinks", "inquired", "enquired",
        "barked", "croaked", "drawled", "teased", "joked", "corrected", "confirmed", "offered", "promised", "ordered",
    ]

    /// The stretches that only say who is talking ("he said", "asked Marilla sharply", "Then
    /// she said:"), which an audiobook with a voice for each part often leaves out.
    static func tags(in words: [SpokenWord]) -> [Range<Int>] {
        var tags: [Range<Int>] = []
        var isQuoted = false
        var sentence = 0
        for i in words.indices {
            if words[i].opensQuote {
                // "She turned to him and said, “": all of it, when it's short.
                if !isQuoted, i > sentence, sentence > 0, i - sentence <= longestLead, tags.last.map({ $0.upperBound <= sentence }) ?? true,
                   words[max(sentence, i - 3) ..< i].contains(where: { sayings.contains($0.key) }) { tags.append(sentence ..< i) }
                isQuoted = true
            }
            if words[i].closesQuote {
                isQuoted = false
                var end = i + 1
                var pause: Int?
                while end < words.count, !words[i].endsParagraph, !words[end].opensQuote {
                    end += 1
                    if words[end - 1].endsParagraph || words[end - 1].endsSentence { break }
                    if pause == nil, end < words.count, words[end].offset - words[end - 1].offset - words[end - 1].length > 1,
                       !titles.contains(words[end - 1].key) { pause = end }
                }
                // "said Harry, who had …": who he is may be left out by itself.
                if end - i - 1 > longestTag { end = pause ?? end }
                if end > i + 1, end - i - 1 <= longestTag, end < words.count,
                   words[i + 1 ..< min(end, i + 5)].contains(where: { sayings.contains($0.key) }) { tags.append(i + 1 ..< end) }
            }
            if words[i].endsSentence || words[i].endsParagraph || words[i].closesQuote {
                sentence = i + 1
                if words[i].endsParagraph { isQuoted = false }
            }
        }
        return tags
    }

    private static let longestTag = 10
    private static let longestLead = 6

    /// The word holding a place in a text, or the next one when the place is between words
    /// (within reason: a row of asterisks isn't a word).
    static func wordRange(in text: NSString, at index: Int) -> NSRange? {
        func isInside(_ i: Int) -> Bool {
            guard i >= 0, i < text.length else { return false }
            if isWordUnit(text.character(at: i)) { return true }
            return isApostrophe(text.character(at: i)) && i > 0 && i + 1 < text.length
                && isWordUnit(text.character(at: i - 1)) && isWordUnit(text.character(at: i + 1))
        }
        guard index >= 0, let inside = (index ..< min(index + 40, max(index, text.length))).first(where: isInside) else { return nil }
        var start = inside
        var end = inside + 1
        while isInside(start - 1) { start -= 1 }
        while isInside(end) { end += 1 }
        return NSRange(location: start, length: end - start)
    }

    private static func isApostrophe(_ unit: UInt16) -> Bool {
        unit == 0x27 || unit == 0x2019 || unit == 0x02BC
    }

    /// Letters and digits; anything past Latin punctuation counts as a letter except the
    /// general punctuation, symbol and picture-placeholder ranges.
    private static func isWordUnit(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x30 ... 0x39, 0x41 ... 0x5A, 0x61 ... 0x7A: true
        case 0 ..< 0xC0, 0xD7, 0xF7: false
        case 0x02BC, 0x2000 ... 0x2BFF, 0x3000 ... 0x303F, 0xD800 ... 0xF8FF, 0xFE00 ... 0xFE0F, 0xFF00 ... 0xFF0F, 0xFFF0 ... 0xFFFF: false
        default: true
        }
    }

    private static func fold(_ units: ArraySlice<UInt16>) -> String {
        var ascii: [UInt8] = []
        ascii.reserveCapacity(units.count)
        for unit in units {
            switch unit {
            case 0x41 ... 0x5A: ascii.append(UInt8(unit) + 0x20)
            case 0x27, 0x2019, 0x02BC: continue
            case 0 ..< 0x80: ascii.append(UInt8(unit))
            default:
                return String(decoding: units, as: UTF16.self)
                    .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                    .lowercased()
                    .filter { $0.isLetter || $0.isNumber }
            }
        }
        return String(decoding: ascii, as: UTF8.self)
    }

    private static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
                               "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// Small numbers and years in words: books and speech-to-text each pick figures or words
    /// as they like. Other figures stay as they are.
    private static func spelledOut(_ key: String) -> [String] {
        guard key.utf8.count <= 4, let first = key.utf8.first, first >= 0x30, first <= 0x39, let n = Int(key) else { return [key] }
        if n < 100 { return small(n) }
        if n >= 1100, n < 2000, n % 100 != 0 { return small(n / 100) + (n % 100 < 10 ? ["oh"] : []) + small(n % 100) }
        return [key]
    }

    private static func small(_ n: Int) -> [String] {
        if n < 20 { return [ones[n]] }
        return n % 10 == 0 ? [tens[n / 10]] : [tens[n / 10], ones[n % 10]]
    }
}

/// Every word of a book in reading order, with where each one is and where else it's used.
struct BookWords {
    struct Place: Equatable {
        var chapter: Int
        var offset: Int
        var length: Int
    }

    private(set) var ids: [Int32] = []
    private var offsets: [Int32] = []
    private var lengths: [Int32] = []
    /// How many letters (and the spaces between words) come before each word, and in all.
    private var letters: [Int32] = [0]
    /// The first word of each chapter given, and which chapter that is.
    private var starts: [Int] = []
    private var chapters: [Int] = []
    /// The last word of each paragraph and chapter.
    private var paragraphEnds: Set<Int32> = []
    /// The stretches a narrator may leave out ("he said"), by the word before and by the last word.
    private var tagsAfter: [Int: Range<Int>] = [:]
    private var tagsEnding: [Int: Range<Int>] = [:]
    private var vocabulary: [String: Int32] = [:]
    /// The same the other way round, by id.
    private var keys: [String] = []
    /// The places each word is used, one word after another: word `id` has
    /// `uses[useStarts[id] ..< useStarts[id + 1]]`, in reading order.
    private var useStarts: [Int] = []
    private var uses: [Int32] = []
    /// How much hearing this word says about the place: little for "the", a lot for a name.
    private var weights: [Float] = []

    var count: Int { ids.count }

    /// `chapters` in reading order: each one's reading-order index and its words.
    init(chapters: [(index: Int, words: [SpokenWord])]) {
        let total = chapters.reduce(0) { $0 + $1.words.count }
        ids.reserveCapacity(total)
        offsets.reserveCapacity(total)
        lengths.reserveCapacity(total)
        for chapter in chapters where !chapter.words.isEmpty {
            starts.append(ids.count)
            self.chapters.append(chapter.index)
            for tag in SpokenText.tags(in: chapter.words) {
                let tag = tag.lowerBound + ids.count ..< tag.upperBound + ids.count
                tagsAfter[tag.lowerBound - 1] = tag
                tagsEnding[tag.upperBound - 1] = tag
            }
            for word in chapter.words {
                let id = vocabulary[word.key] ?? Int32(vocabulary.count)
                if Int(id) == vocabulary.count {
                    vocabulary[word.key] = id
                    keys.append(word.key)
                }
                if word.endsParagraph { paragraphEnds.insert(Int32(ids.count)) }
                ids.append(id)
                offsets.append(Int32(clamping: word.offset))
                lengths.append(Int32(clamping: word.length))
                letters.append((letters.last ?? 0) + Int32(clamping: word.length) + 1)
            }
            paragraphEnds.insert(Int32(ids.count - 1))
        }
        var counts = [Int](repeating: 0, count: vocabulary.count + 1)
        for id in ids { counts[Int(id) + 1] += 1 }
        for i in 1 ..< max(1, counts.count) { counts[i] += counts[i - 1] }
        useStarts = counts
        uses = [Int32](repeating: 0, count: ids.count)
        for (i, id) in ids.enumerated() {
            uses[counts[Int(id)]] = Int32(i)
            counts[Int(id)] += 1
        }
        let whole = log(Double(max(ids.count, 2)))
        weights = (0 ..< vocabulary.count).map { id in
            let used = Double(useStarts[id + 1] - useStarts[id])
            return Float(0.35 + 1.15 * (1 - log(used) / whole))
        }
    }

    /// The number a word goes by here, or -1 when the book never uses it.
    func id(of key: String) -> Int32 { vocabulary[key] ?? -1 }

    /// A word of the book, folded.
    func key(of word: Int) -> String { keys[Int(ids[word])] }

    func weight(of id: Int32) -> Float { weights[Int(id)] }

    func uses(of id: Int32) -> ArraySlice<Int32> { uses[useStarts[Int(id)] ..< useStarts[Int(id) + 1]] }

    func place(of word: Int) -> Place? {
        guard ids.indices.contains(word), let slot = starts.lastIndex(where: { $0 <= word }) else { return nil }
        return Place(chapter: chapters[slot], offset: Int(offsets[word]), length: Int(lengths[word]))
    }

    /// How many letters of narration come before a word (or the end of the book).
    func letters(before word: Int) -> Int { Int(letters[min(max(0, word), count)]) }

    /// More than a space is printed between this word and the next: a comma, a full stop.
    func isBeforePunctuation(_ word: Int) -> Bool {
        word + 1 < count && offsets[word + 1] - offsets[word] - lengths[word] > 1
    }

    /// A narrator probably pauses after this word: at punctuation, and where a paragraph ends
    /// (canonical text doesn't always have anything between two paragraphs).
    func isBeforePause(_ word: Int) -> Bool {
        isBeforePunctuation(word) || paragraphEnds.contains(Int32(word))
    }

    /// The "he said" that comes right after this word, when there is one.
    func tag(after word: Int) -> Range<Int>? { tagsAfter[word] }

    /// The "he said" this word is the last of.
    func tag(endingWith word: Int) -> Range<Int>? { tagsEnding[word] }

    /// The word at (or the next one after) an offset in a chapter.
    func word(chapter: Int, offset: Int) -> Int? {
        guard !ids.isEmpty else { return nil }
        guard let slot = chapters.firstIndex(where: { $0 >= chapter }) else { return ids.count - 1 }
        guard chapters[slot] == chapter else { return starts[slot] }
        var low = starts[slot]
        var high = slot + 1 < starts.count ? starts[slot + 1] : ids.count
        while low < high {
            let mid = (low + high) / 2
            if Int(offsets[mid]) + Int(lengths[mid]) <= offset { low = mid + 1 } else { high = mid }
        }
        return min(low, ids.count - 1)
    }
}

// MARK: - Hearing it

/// The last words heard. Speech-to-text sends a guess at the sentence under way, changes its
/// mind, then settles it; only the end of it all is ever needed, and nothing else is kept.
struct HeardWords: Equatable {
    /// Enough to find the place in a whole book.
    static let kept = 32

    private(set) var words: [String] = []
    /// Words heard since the start, settled or not.
    private(set) var total = 0
    private var settled: [String] = []
    private var settledTotal = 0

    /// The guess at what's being said now, replacing the last guess.
    mutating func guess(_ text: String) {
        let keys = SpokenText.words(in: text).map(\.key)
        words = Array((settled + keys).suffix(Self.kept))
        total = settledTotal + keys.count
    }

    /// What was said, for good.
    mutating func settle(_ text: String) {
        let keys = SpokenText.words(in: text).map(\.key)
        settled = Array((settled + keys).suffix(Self.kept))
        settledTotal += keys.count
        words = settled
        total = settledTotal
    }
}

/// Finds the words being narrated in the book, and stays with them.
///
/// To start with (and after losing the place) the last couple of dozen words are looked for
/// in the whole book. From then on only the text around the last place is looked at, which
/// copes with misheard words, and follows Audible's 30-second skips either way. Hearing
/// several words that fit nowhere nearby (credits, another book, a chapter skipped) sends it
/// back to the whole book; the place stays where it was until a better one is certain.
struct NarrationMatcher {
    let book: BookWords
    /// The last word heard, once the place is known.
    private(set) var place: Int?
    /// The word the last of what was heard should be: a word or two past `place` when the
    /// newest words didn't fit the text.
    private(set) var newest: Int?
    /// Nothing has fitted the text for a while.
    private(set) var isLost = false

    /// Where the narration probably is before anything is heard (the page on screen): decides
    /// between passages the book repeats.
    var hint: Int?

    private var totalAtMatch = 0
    /// The last "he said" passed, once it's known whether it was read out.
    private(set) var lastTag: (words: Range<Int>, wasSaid: Bool)?

    init(book: BookWords, hint: Int? = nil) {
        self.book = book
        self.hint = hint
    }

    private static let nearTail = 12
    private static let wholeTail = 24
    /// Heard words that fit nowhere nearby before the whole book is searched.
    private static let missesBeforeSearch = 8
    private static let missesBeforeLost = 30

    /// Takes the last words heard; true when the place moved.
    mutating func hear(_ heard: HeardWords) -> Bool {
        let keys = heard.words.map(book.id(of:))
        let moved = follow(keys, heard)
        if moved { judgeTag(Array(keys.suffix(Self.wholeTail))) }
        return moved
    }

    private mutating func follow(_ keys: [Int32], _ heard: HeardWords) -> Bool {
        guard keys.count >= 3 else { return false }
        if let place {
            let tail = Array(keys.suffix(Self.nearTail))
            let missed = heard.total - totalAtMatch
            // Straight on from the last place: a few words are enough, or a few more once
            // what's being said has stopped fitting (it may not be this book any longer).
            let sure = missed < 6
            if let next = align(tail, in: place - 12 ..< place + 30),
               next.matched >= (sure ? 3 : 5), next.score >= (sure ? 1.8 : 3.6)
            {
                return move(to: next.end, trailing: next.trailing, heard: heard.total)
            }
            // A skip back or ahead, or a lost stretch: needs more to go on.
            if let next = align(tail, in: place - 260 ..< place + 320), next.matched >= 5, next.score >= 4.2 {
                return move(to: next.end, trailing: next.trailing, heard: heard.total)
            }
            guard missed >= Self.missesBeforeSearch else { return false }
            // Only what was heard since the place was lost.
            let since = Array(keys.suffix(min(missed + 2, Self.wholeTail)))
            if let found = search(since) { return move(to: found, heard: heard.total) }
            if missed >= Self.missesBeforeLost { isLost = true }
            return false
        }
        guard let found = search(Array(keys.suffix(Self.wholeTail))) else { return false }
        return move(to: found, heard: heard.total)
    }

    private mutating func move(to word: Int, trailing: Int = 0, heard total: Int) -> Bool {
        totalAtMatch = total
        isLost = false
        // A changed guess can end a word or two earlier; the narration didn't go back.
        if let place, word <= place, place - word < 6 { return false }
        place = word
        newest = min(word + trailing, book.count - 1)
        return true
    }

    /// Whether the "he said" the narration has just gone past was read out, from the words heard.
    private mutating func judgeTag(_ heard: [Int32]) {
        guard let place else { return }
        for word in stride(from: place - 1, to: max(0, place - 8), by: -1) {
            guard let tag = book.tag(endingWith: word) else { continue }
            guard lastTag?.words != tag else { return }
            let stretch = tag.lowerBound - 8 ..< place + 1
            guard let said = align(heard, in: stretch, skippingTags: false), let either = align(heard, in: stretch) else { return }
            lastTag = (tag, either.score - said.score < 0.4)
            return
        }
    }

    // MARK: Matching

    struct Match: Equatable {
        /// The book's word that matched the last of the words heard.
        var end: Int
        var score: Float
        var matched: Int
        /// How many words were heard after that one.
        var trailing = 0
    }

    /// The best fit of the words heard (-1 for words the book doesn't use) in a stretch of
    /// the book, allowing wrong, missing and extra words. It has to reach the last few words
    /// heard, or it says nothing about now. A "he said" can be left out at next to no cost.
    func align(_ heard: [Int32], in stretch: Range<Int>, skippingTags: Bool = true) -> Match? {
        let window = stretch.clamped(to: 0 ..< book.count)
        guard !window.isEmpty, !heard.isEmpty else { return nil }
        let wrong: Float = -0.7
        let skipped: Float = -0.6
        let unsaid: Float = -0.1
        let width = window.count
        // By column: the one before the "he said" that ends there.
        var shortcuts = [Int](repeating: -1, count: width + 1)
        if skippingTags {
            for j in 1 ... width {
                guard let tag = book.tag(endingWith: window.lowerBound + j - 1), tag.lowerBound >= window.lowerBound else { continue }
                shortcuts[j] = tag.lowerBound - window.lowerBound
            }
        }
        var scores = [Float](repeating: 0, count: width + 1)
        var matches = [Int32](repeating: 0, count: width + 1)
        var best: Match?
        for (i, id) in heard.enumerated() {
            var diagonalScore = scores[0]
            var diagonalMatches = matches[0]
            let trailing = heard.count - 1 - i
            for j in 1 ... width {
                let aboveScore = scores[j]
                let aboveMatches = matches[j]
                let isMatch = id >= 0 && book.ids[window.lowerBound + j - 1] == id
                var score = diagonalScore + (isMatch ? book.weight(of: id) : wrong)
                var count = diagonalMatches + (isMatch ? 1 : 0)
                if aboveScore + skipped > score { score = aboveScore + skipped; count = aboveMatches }
                if scores[j - 1] + skipped > score { score = scores[j - 1] + skipped; count = matches[j - 1] }
                if shortcuts[j] >= 0, scores[shortcuts[j]] + unsaid > score { score = scores[shortcuts[j]] + unsaid; count = matches[shortcuts[j]] }
                if score <= 0 { score = 0; count = 0 }
                diagonalScore = aboveScore
                diagonalMatches = aboveMatches
                scores[j] = score
                matches[j] = count
                guard isMatch, trailing <= 3 else { continue }
                let final = score - Float(trailing) * 0.4
                if final > (best?.score ?? 0) {
                    best = Match(end: window.lowerBound + j - 1, score: final, matched: Int(count), trailing: trailing)
                }
            }
        }
        return best
    }

    /// The place in the whole book the words heard fit, when it's clearly the only one.
    func search(_ heard: [Int32]) -> Int? {
        guard heard.count >= 6 else { return nil }
        // Pairs of words in the right order vote for where the first word heard would be.
        var votes: [Int: Float] = [:]
        for i in heard.indices {
            for step in 1 ... 2 where i + step < heard.count {
                let a = heard[i], b = heard[i + step]
                guard a >= 0, b >= 0 else { continue }
                let byFirst = book.uses(of: a).count <= book.uses(of: b).count
                let uses = byFirst ? book.uses(of: a) : book.uses(of: b)
                guard uses.count <= 4000 else { continue }
                let worth = book.weight(of: a) + book.weight(of: b)
                for use in uses {
                    let first = byFirst ? Int(use) : Int(use) - step
                    guard first >= 0, first + step < book.count,
                          book.ids[first] == a, book.ids[first + step] == b else { continue }
                    // A few buckets wide, so a missing word doesn't split the vote.
                    votes[(first - i + heard.count) / 6, default: 0] += worth
                }
            }
        }
        guard !votes.isEmpty else { return nil }
        var candidates: [(bucket: Int, votes: Float)] = votes.map { ($0.key, $0.value + (votes[$0.key + 1] ?? 0)) }
        candidates.sort { $0.votes != $1.votes ? $0.votes > $1.votes : $0.bucket < $1.bucket }

        var found: [Match] = []
        for candidate in candidates.prefix(12) {
            let start = candidate.bucket * 6 - heard.count
            guard let match = align(heard, in: start - 8 ..< start + heard.count + 24) else { continue }
            if let i = found.firstIndex(where: { abs($0.end - match.end) < 20 }) {
                if match.score > found[i].score { found[i] = match }
            } else {
                found.append(match)
            }
        }
        found.sort { $0.score > $1.score }
        guard let best = found.first, best.matched >= 6, best.score >= 5 else { return nil }
        // Most of what was heard has to fit, not just a stock phrase inside it.
        guard Double(best.matched) >= Double(heard.count) * 0.55 else { return nil }
        guard found.count > 1, best.score - found[1].score < 2 else { return best.end }
        // The book says this in more than one place: go with the one by the page on screen.
        guard let near = place ?? hint else { return nil }
        let level = found.filter { best.score - $0.score < 2 }
        let closest = level.min { abs($0.end - near) < abs($1.end - near) }
        return closest.flatMap { abs($0.end - near) <= 1500 ? $0.end : nil }
    }
}

// MARK: - Counting along

/// How a book's text lines up with its narration, a character at a time.
struct NarrationPace: Codable, Equatable {
    enum Source: String, Codable {
        /// The audiobook's chapters are pinned to the text's.
        case chapters
        /// Only the audiobook's length is known.
        case length
        /// Neither: an ordinary narrator's speed.
        case estimate
    }

    let source: Source
    let place: AudioPlace
    /// The length of the whole text.
    let characters: Int
    /// How much longer the narration takes than this says, learned from the lines the reader
    /// taps. Chapter times are right already, so they never stretch.
    private(set) var stretch = 1.0

    /// Characters a second at 1×: about 155 words a minute.
    static let usualSpeed = 14.8

    init(characters: Int, chapters: [Chapters.Chapter], audioSeconds: Int?) {
        self.characters = max(1, characters)
        guard let audioSeconds, audioSeconds > 60 else {
            source = .estimate
            place = AudioPlace(total: Double(self.characters) / Self.usualSpeed)
            return
        }
        let pinned = AudioPlace(total: Double(audioSeconds), chapters: chapters)
        place = pinned
        source = pinned.followsChapters ? .chapters : .length
    }

    /// Seconds into the narration (at 1×) where a character of the text is read.
    func seconds(atCharacter character: Double) -> Double {
        place.seconds(atPercent: character / Double(characters) * 100) * stretch
    }

    func character(atSeconds seconds: Double) -> Double {
        place.exactPercent(at: seconds / stretch) / 100 * Double(characters)
    }

    /// The reader tapped where the narration really is: `heard` seconds of narration (at 1×)
    /// went by while the text moved from one character to the other.
    mutating func learn(from: Double, to: Double, heard: Double) {
        guard source != .chapters, heard >= 45 else { return }
        let expected = (seconds(atCharacter: to) - seconds(atCharacter: from)) / stretch
        guard expected > 0 else { return }
        let real = heard / expected
        // Further out than this, they skipped in the audiobook.
        guard real > 0.6, real < 1.7 else { return }
        // Five minutes says as much as it's going to; less counts for less.
        let trust = min(1, heard / 300)
        stretch += (real - stretch) * max(0.3, trust)
    }
}

/// Where the narration is, counted from the line the reader tapped.
struct NarrationClock: Equatable {
    private(set) var pace: NarrationPace
    private(set) var speed: Double
    /// Narration seconds (at 1×) at `since`, or where it stands while paused.
    private var seconds = 0.0
    /// Nil while paused.
    private var since: Date?
    /// The last line tapped, and how much narration has been heard since: what the pace is
    /// learned from. Pausing doesn't matter to it; skipping does (see `learn`).
    private var tapped: (character: Double, seconds: Double)?

    static let speeds: ClosedRange<Double> = 0.5 ... 3.5

    init(pace: NarrationPace, speed: Double) {
        self.pace = pace
        self.speed = Self.clamp(speed)
    }

    static func clamp(_ speed: Double) -> Double {
        guard speed.isFinite else { return 1 }
        return (min(speeds.upperBound, max(speeds.lowerBound, speed)) * 20).rounded() / 20
    }

    static func == (a: NarrationClock, b: NarrationClock) -> Bool {
        a.pace == b.pace && a.speed == b.speed && a.seconds == b.seconds && a.since == b.since
    }

    var isRunning: Bool { since != nil }

    /// Better times turned up (the audiobook's chapters loaded): carry on from the same place.
    mutating func use(_ pace: NarrationPace, now: Date) {
        let character = character(at: now)
        self.pace = pace
        seconds = pace.seconds(atCharacter: character)
        if since != nil { since = now }
        // What was heard so far was counted with the old times.
        tapped = nil
    }

    private func seconds(at now: Date) -> Double {
        guard let since else { return seconds }
        return seconds + max(0, now.timeIntervalSince(since)) * speed
    }

    /// The character being read at `now`.
    func character(at now: Date) -> Double {
        pace.character(atSeconds: seconds(at: now))
    }

    /// The narration is at this character now, and playing.
    mutating func start(atCharacter character: Double, now: Date) {
        if let tapped {
            pace.learn(from: tapped.character, to: character, heard: seconds(at: now) - tapped.seconds)
        }
        seconds = pace.seconds(atCharacter: character)
        since = now
        tapped = (character, seconds)
    }

    mutating func pause(at time: Date) {
        guard let since else { return }
        // Never before it last started.
        seconds = seconds(at: max(time, since))
        self.since = nil
    }

    mutating func resume(at now: Date) {
        if since == nil { since = now }
    }

    mutating func setSpeed(_ speed: Double, now: Date) {
        let running = isRunning
        pause(at: now)
        self.speed = Self.clamp(speed)
        if running { since = now }
    }
}

/// Notices the audiobook being paused and played again, from the only thing iOS tells one
/// app about another: whether anything else is playing. Says nothing until it has heard
/// something play, so listening on another device never pauses the page.
struct PlaybackWatch: Equatable {
    enum Change: Equatable {
        case paused(Date)
        case resumed(Date)
    }

    /// Silence shorter than this is a chapter break or a skip.
    static let patience: TimeInterval = 1.5

    private var lastPlaying: Date?
    private(set) var isSilent = false

    /// What changed, if anything, given whether other audio is playing now.
    mutating func sample(isPlaying: Bool, now: Date) -> Change? {
        if isPlaying {
            lastPlaying = now
            guard isSilent else { return nil }
            isSilent = false
            return .resumed(now)
        }
        // It stopped just after it was last heard (which was before the reader left for
        // Audible, when that's where they paused it).
        guard let lastPlaying, !isSilent, now.timeIntervalSince(lastPlaying) >= Self.patience else { return nil }
        isSilent = true
        return .paused(lastPlaying)
    }
}
