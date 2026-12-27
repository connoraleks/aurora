import Foundation
import NaturalLanguage

/// What a word means, from the dictionary inside the app (Resources/Words.tsv, written by
/// scripts/word-definitions.py). iOS shows its own dictionary only on a screen of its own and gives
/// an app no text, so the word card reads this one. It works offline, and the word never leaves the
/// phone.
struct WordDefinitions {
    enum Kind: String {
        case noun = "n", verb = "v", adjective = "a", adverb = "r", name
        case pronoun = "pron", preposition = "prep", conjunction = "conj"

        var label: String {
            switch self {
            case .noun: "noun"
            case .verb: "verb"
            case .adjective: "adjective"
            case .adverb: "adverb"
            case .name: "name"
            case .pronoun: "pronoun"
            case .preposition: "preposition"
            case .conjunction: "conjunction"
            }
        }
    }

    /// One word as one kind of word: "gesture" the noun, or "gesture" the verb.
    struct Entry: Equatable, Identifiable {
        /// The word as the dictionary writes it: "lummox" for "lummox's".
        let word: String
        let kind: Kind
        let meanings: [String]
        var id: String { "\(word)|\(kind.rawValue)" }
    }

    static let bundled: WordDefinitions? = Bundle.main.url(forResource: "Words", withExtension: "tsv").flatMap { WordDefinitions(file: $0) }

    /// Every line of the file, sorted by the bytes of its first column. Mapped, so a lookup reads
    /// only the few pages of the file it lands on.
    private let data: Data

    init?(file: URL) {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        self.data = data
    }

    init(data: Data) { self.data = data }

    /// What `word` means, the kind of word it is in `sentence` first. Empty when it isn't here.
    func entries(for word: String, in sentence: String = "") -> [Entry] {
        var word = word
        var found = known(word, as: word)
        // Whole first: a few end like a possessive by themselves ("Alzheimer's").
        if found.isEmpty {
            word = Self.withoutPossessive(word)
            found = known(word, as: word)
        }
        for (base, kinds) in Self.bases(of: Self.key(word)) {
            found += known(base, as: word).filter { kinds.contains($0.kind) }
        }
        if found.isEmpty, let whole = Self.withItsG(word) { found = known(whole, as: whole) }
        var seen = Set<String>()
        found = found.filter { seen.insert($0.id).inserted }
        guard found.count > 1,
              let kind = Self.kind(of: word, in: sentence) ?? Self.kindFromTheWordBefore(word, in: sentence, among: Set(found.map(\.kind)))
        else { return found }
        return found.filter { $0.kind == kind } + found.filter { $0.kind != kind }
    }

    /// The entries under one word, then those of the words it is an irregular form of ("wore").
    private func known(_ word: String, as written: String) -> [Entry] {
        var entries: [Entry] = [], forms: [String] = []
        for line in lines(for: Self.key(word)) {
            guard line.count > 3, Self.fits(line[1], written: written) else { continue }
            if line[2] == "=" {
                forms += line[3...]
            } else if let kind = Kind(rawValue: line[2]) {
                entries.append(Entry(word: line[1], kind: kind, meanings: Array(line[3...])))
            }
        }
        for form in forms {
            for line in lines(for: Self.key(form)) where line.count > 3 && line[1] == form {
                guard let kind = Kind(rawValue: line[2]) else { continue }
                entries.append(Entry(word: form, kind: kind, meanings: Array(line[3...])))
            }
        }
        return entries
    }

    // MARK: - Finding a word in the file

    private func lines(for key: String) -> [[String]] {
        guard !key.isEmpty else { return [] }
        let wanted = Array(key.utf8)
        return data.withUnsafeBytes { bytes in
            let newline = UInt8(ascii: "\n"), tab = UInt8(ascii: "\t")
            func lineStart(_ index: Int) -> Int {
                var i = index
                while i > 0, bytes[i - 1] != newline { i -= 1 }
                return i
            }
            func lineEnd(_ index: Int) -> Int {
                var i = index
                while i < bytes.count, bytes[i] != newline { i += 1 }
                return i
            }
            /// How the key of the line starting here compares with the one wanted.
            func order(_ start: Int) -> Int {
                var i = 0
                while start + i < bytes.count, bytes[start + i] != tab {
                    guard i < wanted.count else { return 1 }
                    if bytes[start + i] != wanted[i] { return bytes[start + i] < wanted[i] ? -1 : 1 }
                    i += 1
                }
                return i == wanted.count ? 0 : -1
            }
            // The first line whose key isn't before the one wanted.
            var low = 0, high = bytes.count
            while low < high {
                let start = lineStart((low + high) / 2)
                if order(start) < 0 { low = min(lineEnd(start) + 1, bytes.count) } else { high = start }
            }
            var lines: [[String]] = []
            while low < bytes.count, order(low) == 0 {
                let end = lineEnd(low)
                lines.append(String(decoding: bytes[low..<end], as: UTF8.self).components(separatedBy: "\t"))
                low = end + 1
            }
            return lines
        }
    }

    /// Lowercase, no accents, a straight apostrophe: the same as `key` in word-definitions.py.
    static func key(_ word: String) -> String {
        let plain = word.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").decomposedStringWithCanonicalMapping
        return String(String.UnicodeScalarView(plain.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark }))
    }

    /// "March" the month isn't what a small "march" means, nor "Grant" the president a "grant".
    /// A capital on the page can also just start a sentence, so small words always fit.
    private static func fits(_ word: String, written: String) -> Bool {
        guard word != word.lowercased(), written != word else { return true }
        if written.count > 1, written == written.uppercased() { return true }
        let onlyTheFirst = word.dropFirst() == word.dropFirst().lowercased()[...]
        return onlyTheFirst && written.first?.isUppercase == true
    }

    // MARK: - The word a form comes from

    /// "lummox's" is about a lummox, and "soldiers'" about soldiers.
    static func withoutPossessive(_ word: String) -> String {
        for ending in ["'s", "\u{2019}s", "'S", "\u{2019}S", "'", "\u{2019}"] where word.hasSuffix(ending) && word.count > ending.count {
            return String(word.dropLast(ending.count))
        }
        return word
    }

    /// Dialogue drops it: "lookin'". The apostrophe is already gone.
    private static func withItsG(_ word: String) -> String? {
        word.count > 4 && word.lowercased().hasSuffix("in") ? word + "g" : nil
    }

    /// Regular endings and what stands there without them. The irregular ones ("wore", "wagged")
    /// are in the file.
    private static let endings: [(ending: String, instead: String, kinds: Set<Kind>)] = [
        ("ies", "y", [.noun, .verb]), ("men", "man", [.noun]), ("ves", "f", [.noun]), ("ves", "fe", [.noun]),
        ("es", "", [.noun, .verb]), ("s", "", [.noun, .verb, .name]),
        ("ied", "y", [.verb]), ("ed", "", [.verb]), ("ed", "e", [.verb]),
        ("ing", "", [.verb]), ("ing", "e", [.verb]),
        ("iest", "y", [.adjective]), ("est", "", [.adjective]), ("est", "e", [.adjective]),
        ("ier", "y", [.adjective]), ("er", "", [.adjective]), ("er", "e", [.adjective]),
        ("ily", "y", [.adjective]), ("ly", "", [.adjective]),
    ]

    private static func bases(of key: String) -> [(String, Set<Kind>)] {
        endings.compactMap { rule in
            guard key.hasSuffix(rule.ending), !key.hasSuffix("ss") else { return nil }
            let stem = key.dropLast(rule.ending.count)
            // Shorter than this it is a word of its own: "his" isn't two of "hi".
            return stem.count >= (rule.ending == "s" ? 3 : 2) ? (stem + rule.instead, rule.kinds) : nil
        }
    }

    // MARK: - The kind of word it is in its sentence

    /// Where the word is in its sentence, as a whole word: the "art" in "the heart of his art".
    static func range(of word: String, in sentence: String) -> Range<String.Index>? {
        let whole = "\\b\(NSRegularExpression.escapedPattern(for: word))\\b"
        return sentence.range(of: whole, options: [.regularExpression, .caseInsensitive]) ?? sentence.range(of: word, options: .caseInsensitive)
    }

    /// Done once before the first tagger: until something asks this, iOS doesn't load its English and
    /// calls every word "other". The answer itself is no use, it leaves out kinds the tagger then
    /// tells (both seen on iOS 27.2).
    private static let loadIOSEnglish: Void = { _ = NLTagger.availableTagSchemes(for: .word, language: .english) }()

    private static func kind(of word: String, in sentence: String) -> Kind? {
        guard let range = Self.range(of: word, in: sentence) else { return nil }
        _ = loadIOSEnglish
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
        tagger.string = sentence
        tagger.setLanguage(.english, range: sentence.startIndex..<sentence.endIndex)
        guard let tag = tagger.tag(at: range.lowerBound, unit: .word, scheme: .nameTypeOrLexicalClass).0 else { return nil }
        switch tag {
        case .noun: return .noun
        case .verb: return .verb
        case .adjective: return .adjective
        case .adverb: return .adverb
        case .pronoun, .determiner: return .pronoun
        case .preposition: return .preposition
        case .conjunction: return .conjunction
        case .personalName, .placeName, .organizationName: return .name
        default: return nil
        }
    }

    private static let beforeAVerb: Set<String> = [
        "to", "i", "you", "he", "she", "it", "we", "they", "who", "can", "could", "will", "would", "shall", "should", "may", "might", "must",
        "don't", "doesn't", "didn't", "can't", "couldn't", "won't", "wouldn't", "shouldn't", "let's",
    ]
    private static let beforeANoun: Set<String> = [
        "the", "a", "an", "of", "my", "your", "his", "its", "our", "their", "this", "these", "those", "every", "each", "some", "no",
    ]

    /// For when iOS can't say what kind of word this is, such as when its English isn't on the phone.
    /// The word before it often can: "to wear", "the wear".
    static func kindFromTheWordBefore(_ word: String, in sentence: String, among kinds: Set<Kind>) -> Kind? {
        guard let range = Self.range(of: word, in: sentence) else { return nil }
        let before = sentence[..<range.lowerBound]
        guard before.last?.isWhitespace == true, let last = before.split(whereSeparator: \.isWhitespace).last else { return nil }
        let previous = key(String(last)).trimmingCharacters(in: CharacterSet(charactersIn: "\"\u{201C}\u{2018}(\u{2014}"))
        if kinds.contains(.verb), beforeAVerb.contains(previous) { return .verb }
        // "The blue coat": an adjective stands there too, so leave those as they are.
        if kinds.contains(.noun), !kinds.contains(.adjective), beforeANoun.contains(previous) { return .noun }
        return nil
    }
}
