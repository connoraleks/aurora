import Foundation

/// Chapters as the common language between formats: a book's text chapter list (starts as a
/// percent of the text) and audio chapter list (starts in seconds), matched by title, so
/// "Chapter 12, 14:03 in" and "page 210" land on the same spot. Mirrors src/domain/chapters.ts.
enum Chapters {
    struct TextChapter: Equatable {
        var title: String
        var startPercent: Double
    }

    struct AudioChapter: Equatable {
        var title: String
        var startSeconds: Int
    }

    struct Lists: Equatable {
        var text: [TextChapter] = []
        var audio: [AudioChapter] = []
        /// Runtime of the audiobook edition the audio list belongs to.
        var audioSeconds: Int?
    }

    /// One entry in the merged list readers pick from.
    struct Chapter: Identifiable, Equatable, Hashable {
        var index: Int
        var title: String
        var startPercent: Double
        var endPercent: Double
        var audioStart: Int?
        var audioEnd: Int?
        var id: Int { index }
    }

    private static let numberWords: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
    ]
    private static let tens: [String: Int] = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]

    private static func wordsToNumber(_ words: String) -> Int? {
        let parts = words.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
        if parts.count == 1 { return numberWords[parts[0]] ?? tens[parts[0]] }
        if parts.count == 2, let t = tens[parts[0]], let o = numberWords[parts[1]], o < 10 { return t + o }
        return nil
    }

    private static func romanToNumber(_ text: String) -> Int? {
        let values: [Character: Int] = ["i": 1, "v": 5, "x": 10, "l": 50, "c": 100]
        let chars = Array(text)
        guard !chars.isEmpty, chars.allSatisfy({ values[$0] != nil }) else { return nil }
        var total = 0
        for (i, c) in chars.enumerated() {
            let cur = values[c]!
            let next = i + 1 < chars.count ? values[chars[i + 1]]! : 0
            total += cur < next ? -cur : cur
        }
        return total > 0 ? total : nil
    }

    /// "Chapter 12", "12", "CHAPTER TWELVE", "12. The Storm" → "ch:12"; anything else → its words.
    static func key(_ title: String) -> String {
        let folded = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")).lowercased()
        let cleaned = String(folded.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == " " ? $0 : " " })
            .split(separator: " ").joined(separator: " ")
        let words = cleaned.split(separator: " ").map(String.init)
        guard let first = words.first else { return "" }
        let prefixed = ["chapter", "ch", "chap"].contains(first) && words.count > 1
        let rest = prefixed ? Array(words.dropFirst()) : words
        if let lead = rest.first, let n = Int(lead.prefix { $0.isNumber }), lead.first?.isNumber == true, lead.allSatisfy(\.isNumber) {
            return "ch:\(n)"
        }
        if !prefixed {
            if let n = wordsToNumber(cleaned) { return "ch:\(n)" }
            return cleaned
        }
        for count in [2, 1] where rest.count >= count {
            if let n = wordsToNumber(rest.prefix(count).joined(separator: " ")) { return "ch:\(n)" }
        }
        if let n = romanToNumber(rest[0]) { return "ch:\(n)" }
        return cleaned
    }

    // MARK: - Names

    private enum NumberStyle: CaseIterable { case digits, words, roman }

    /// What may stand around a chapter's number: "1.", "(IV)", "- 3 -".
    private static let aroundNumber = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".:()[]*•#-–—\u{200B}\u{FEFF}"))
    private static let romanNumeral = #"^(?=.)c{0,3}(?:xc|xl|l?x{0,3})(?:ix|iv|v?i{0,3})$"#

    /// A title that is only a number: "12", "IV.", "Twenty-one". Not a year ("1921"), and not a
    /// name that happens to be spelled like a numeral ("Vi", "Liv").
    private static func onlyNumber(_ title: String) -> (style: NumberStyle, value: Int, text: String)? {
        let t = title.trimmingCharacters(in: aroundNumber)
        if (1 ... 3).contains(t.count), t.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(t) { return (.digits, n, String(n)) }
        let lower = t.lowercased()
        if t == lower || t == t.uppercased(), lower.range(of: romanNumeral, options: .regularExpression) != nil, let n = romanToNumber(lower) {
            return (.roman, n, t.uppercased())
        }
        guard let n = wordsToNumber(lower) else { return nil }
        var text = "", opens = true
        for c in lower {
            text += opens ? c.uppercased() : String(c)
            opens = c == " " || c == "-"
        }
        return (.words, n, text)
    }

    /// A chapter's name on its own: "I" is "Chapter I", anything that isn't only a number stays.
    static func name(_ title: String) -> String {
        onlyNumber(title).map { "Chapter \($0.text)" } ?? title
    }

    /// The names of a book's chapters as readers see them: "I" becomes "Chapter I". The whole
    /// list decides, because a bare number isn't always a chapter: beside "Chapter 1" it is a
    /// part or a section, and so is the rarer of two kinds of numbers. Mirrors chapterNames in
    /// src/domain/chapters.ts, which says why for each rule.
    static func names(_ titles: [String]) -> [String] {
        let numbers = titles.map(onlyNumber)
        let others = zip(titles, numbers).filter { $0.1 == nil }.map { $0.0.trimmingCharacters(in: .whitespacesAndNewlines) }
        func saysChapter(_ title: String) -> Bool {
            title.range(of: #"^(?:chapter|chap|ch)\b"#, options: [.regularExpression, .caseInsensitive]) != nil && key(title).hasPrefix("ch:")
        }
        if others.contains(where: saysChapter) { return titles }
        var style = NumberStyle.digits, values: [Int] = []
        for next in NumberStyle.allCases {
            let found = numbers.compactMap { $0?.style == next ? $0?.value : nil }
            if found.count > values.count { (style, values) = (next, found) }
        }
        guard let first = values.first, let last = values.last, first <= last else { return titles }
        if style == .roman, others.contains(where: { $0.range(of: "^[A-Za-z]$", options: .regularExpression) != nil }) { return titles }
        if others.filter({ key($0).hasPrefix("ch:") }).count >= values.count { return titles }
        return zip(titles, numbers).map { title, number in
            guard let number, number.style == style else { return title }
            return "Chapter \(number.text)"
        }
    }

    /// Text list first (with audio times where titles match, in order); else the audio list placed by time.
    /// Titles come out as `names` gives them, so nothing that shows a chapter has to think of it.
    static func merge(_ lists: Lists) -> [Chapter] {
        var text = lists.text, audio = lists.audio
        for (i, name) in names(text.map(\.title)).enumerated() { text[i].title = name }
        for (i, name) in names(audio.map(\.title)).enumerated() { audio[i].title = name }
        func audioEnd(_ j: Int) -> Int? { j + 1 < audio.count ? audio[j + 1].startSeconds : lists.audioSeconds }

        if !text.isEmpty {
            var matches = Array(repeating: -1, count: text.count)
            if !audio.isEmpty, lists.audioSeconds != nil {
                let keys = audio.map { key($0.title) }
                var from = 0
                for (i, t) in text.enumerated() {
                    let k = key(t.title)
                    if let j = (from ..< keys.count).first(where: { keys[$0] == k }) {
                        matches[i] = j
                        from = j + 1
                    }
                }
            }
            return text.enumerated().map { i, t in
                let j = matches[i]
                return Chapter(
                    index: i, title: t.title,
                    startPercent: clamp(t.startPercent),
                    endPercent: i + 1 < text.count ? clamp(text[i + 1].startPercent) : 100,
                    audioStart: j >= 0 ? audio[j].startSeconds : nil,
                    audioEnd: j >= 0 ? audioEnd(j) : nil
                )
            }
        }
        guard !audio.isEmpty, let total = lists.audioSeconds, total > 0 else { return [] }
        return audio.enumerated().map { i, a in
            Chapter(
                index: i, title: a.title,
                startPercent: clamp(Double(a.startSeconds) / Double(total) * 100),
                endPercent: i + 1 < audio.count ? clamp(Double(audio[i + 1].startSeconds) / Double(total) * 100) : 100,
                audioStart: a.startSeconds,
                audioEnd: audioEnd(i)
            )
        }
    }

    static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return (min(100, max(0, value)) * 100).rounded() / 100
    }

    static func chapter(at percent: Double, in chapters: [Chapter]) -> Chapter? {
        var found = chapters.first
        for c in chapters {
            if c.startPercent <= percent { found = c } else { break }
        }
        return found
    }

    static func percent(in chapter: Chapter, fraction: Double) -> Double {
        let f = min(1, max(0, fraction))
        return clamp(chapter.startPercent + f * (chapter.endPercent - chapter.startPercent))
    }

    /// Chapter times only apply to the same narration (within 3% of its runtime).
    static func sameAudioEdition(book: Int?, listener: Int?) -> Bool {
        guard let book, book > 0 else { return false }
        guard let listener, listener > 0 else { return true }
        return abs(Double(book - listener)) / Double(book) <= 0.03
    }

    static func percent(fromAudio position: Int, total: Int, chapters: [Chapter]) -> Double {
        for c in chapters {
            guard let start = c.audioStart, let end = c.audioEnd else { continue }
            if position >= start, position < end {
                return percent(in: c, fraction: Double(position - start) / Double(max(1, end - start)))
            }
        }
        return clamp(Double(position) / Double(max(1, total)) * 100)
    }

    static func audio(fromPercent percent: Double, total: Int, chapters: [Chapter]) -> Int {
        if let c = chapter(at: percent, in: chapters), let start = c.audioStart, let end = c.audioEnd, c.endPercent > c.startPercent {
            let f = min(1, max(0, (percent - c.startPercent) / (c.endPercent - c.startPercent)))
            return Int((Double(start) + f * Double(end - start)).rounded())
        }
        return Int((percent / 100 * Double(total)).rounded())
    }

    enum ChapterTime {
        case elapsed(Int)
        case left(Int)
    }

    /// A chapter plus time into it (or left in it), as a percent of the book.
    static func percent(in chapter: Chapter, time: ChapterTime, fallbackLength: Int? = nil) -> Double {
        let length: Int? = {
            if let s = chapter.audioStart, let e = chapter.audioEnd { return e - s }
            return fallbackLength
        }()
        guard let length, length > 0 else { return chapter.startPercent }
        switch time {
        case .elapsed(let s): return percent(in: chapter, fraction: Double(s) / Double(length))
        case .left(let s): return percent(in: chapter, fraction: Double(length - s) / Double(length))
        }
    }

    // MARK: - Chapter count

    /// Entries in a chapter list that aren't chapters: credits, part headings, picture
    /// descriptions, notes about the book. Same pattern as the website's NOT_A_CHAPTER.
    private static let notAChapter = try! NSRegularExpression(pattern:
        #"^(?:(?:opening|closing|end|beginning)\s+credits?|credits|dedication|epigraph|copyright|title\s+page|(?:table\s+of\s+)?contents|cover|also\s+by\b.*|praise\s+for\b.*|(?:a\s+)?preview\b.*|sneak\s+peek\b.*|acknowledge?ments?|about\s+the\s+(?:authors?|narrators?|illustrators?|translators?)\b.*|illustration(?:\s+description)?s?|.*\bcontinued|(?:part|book|section|act|volume)\s+(?:\d+|[ivxlc]+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|the\s+(?:first|second|third|fourth|fifth|last|final))(?:\s*[:.\-–—].*)?)$"#)
    private static let backMatter = try! NSRegularExpression(pattern: #"^(?:.*credits?|dedication|acknowledge?ments?|about the\b.*|(?:a )?preview\b.*|sneak peek\b.*)$"#)

    private static func plain(_ title: String) -> String {
        let folded = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")).lowercased()
        let kept = String(folded.map { c -> Character in
            c.isLetter || c.isNumber || " :.-–—".contains(c) ? c : " "
        })
        return kept.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// How many chapters to say a book has ("41 chapters"): credits, part headings,
    /// "Illustration Description" and "… continued" don't count; when most of the rest are
    /// numbered, the distinct numbers. Mirrors chapterCount in src/domain/chapters.ts.
    static func count(_ titles: [String]) -> Int? {
        let content = titles.filter { !matches(notAChapter, plain($0)) }
        let counted = content.isEmpty ? titles.filter { !matches(backMatter, plain($0)) } : content
        guard !counted.isEmpty else { return nil }
        let numbers = Set(counted.map(key).filter { $0.hasPrefix("ch:") })
        return numbers.count * 2 >= counted.count ? numbers.count : counted.count
    }
}
