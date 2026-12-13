import Foundation

// What a recap is told about the story before its own pages. The on-device model can take
// in only a few pages at once, and what it is told about earlier events it tends to retell
// as if they were in the passage. So a recap is given facts about who people are rather
// than the story so far, all made from pages the reader has already read:
//
//   - the narrator's name;
//   - who's who: the people in the passage, each described from the chapter where they
//     first mattered, and where they were last seen (so someone who comes back after
//     thirty chapters is still known);
//   - with a chapter's opening passage only, how the chapter before went;
//   - from earlier books of the same series read in the app: their who's who and their
//     narrator (`SeriesMemory`).
//
// The story so far as such (an outline of the earlier chapters, the chapters that mention
// a name, how the last book went) goes to the question box, not into recaps.
//
// Guards against one mistake growing into many: every who's-who fact comes from a single
// chapter's own text, never from another recap; a sentence of a reply that retells the
// background instead of the passage is dropped; and the outline is taken from the recaps
// as they stand, not rewritten by the model.

// MARK: - Text helpers

private enum Pattern {
    static func make(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: options)
    }

    /// A capitalised word: "Carl", "Mordecai".
    static let capitalised = make(#"\b\p{Lu}\p{Ll}{1,19}\b"#)
    static let lowercase = make(#"\b\p{Ll}{2,20}\b"#)
    /// A name someone is called to their face, mid-sentence: "Get down, Carl!"
    static let addressedInside = make(#"[,;\u2014\u2013]\s*(\p{Lu}\p{Ll}{1,14})(?=\s*[,.!?;\u2026\u2014\u2013]|\s*$)"#)
    /// The same at the start of a sentence: "Carl, get down!"
    static let addressedFirst = make(#"(?:^|[.!?\u2026]\s+)(\p{Lu}\p{Ll}{1,14})(?=\s*[,!?\u2014\u2013]|\s*$)"#)

    /// "Zev: Hello, hello." A name, a colon and what they wrote.
    static let writtenLine = make(#"^\s*\p{Lu}\p{Ll}{1,14}: (\S.*)$"#)

    static func whole(_ word: String, caseInsensitive: Bool = false) -> NSRegularExpression? {
        make("\\b\(NSRegularExpression.escapedPattern(for: word))\\b", caseInsensitive ? [.caseInsensitive] : [])
    }

    static func count(_ word: String, in text: String) -> Int {
        guard let regex = whole(word) else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    static func captures(_ regex: NSRegularExpression?, in text: String) -> [String] {
        guard let regex else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: match.numberOfRanges - 1), in: text).map { String(text[$0]) }
        }
    }
}

extension RecapText {
    /// The text cut to `limit` characters at a sentence end where there is one, else at a word.
    static func trimmed(_ text: String, to limit: Int) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > limit, limit > 0 else { return text }
        let window = text.prefix(limit)
        if let end = window.lastIndex(where: { $0 == "." || $0 == "!" || $0 == "?" }),
           window.distance(from: window.startIndex, to: end) >= limit / 3
        {
            return String(window[...end])
        }
        let cut = window.lastIndex(of: " ") ?? window.endIndex
        return window[..<cut].trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    /// A recap with the narrator called by name. The model falls back on "the narrator"
    /// when a chapter never says who "I" is; recaps made before the name was known get it
    /// swapped in the same way.
    static func naming(_ summary: String, narrator: String?) -> String {
        guard let narrator, !narrator.isEmpty else { return summary }
        var text = summary
        for phrase in ["The unnamed narrator", "the unnamed narrator", "The narrator", "the narrator",
                       "The protagonist", "the protagonist"]
        {
            text = text.replacingOccurrences(of: phrase, with: narrator)
        }
        return text
    }

    /// A reply as one paragraph, cut back to its last whole sentence when the model ran
    /// out of room in the middle of one.
    static func finished(_ reply: String) -> String {
        let text = reply.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard let last = text.last, !".!?\u{201D}\"\u{2019}')".contains(last) else { return text }
        guard let end = text.lastIndex(where: { $0 == "." || $0 == "!" || $0 == "?" }) else { return text }
        let kept = text[...end]
        // Only when most of it is whole sentences; otherwise it is one long sentence.
        return kept.count * 2 >= text.count ? String(kept) : text
    }

    private static let abbreviations: Set<String> = ["mr", "mrs", "ms", "dr", "st", "jr", "sr", "vs", "mt"]

    /// The text's sentences, in order.
    static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        let characters = Array(text)
        for (i, character) in characters.enumerated() {
            current.append(character)
            let next: Character = i + 1 < characters.count ? characters[i + 1] : " "
            let previous: Character = i > 0 ? characters[i - 1] : " "
            let stop = character == "." || character == "!" || character == "?"
            // A closing quote after the full stop belongs to the sentence it closes.
            let quoteAfterStop = (character == "\u{201D}" || character == "\"")
                && (previous == "." || previous == "!" || previous == "?")
            guard (stop && next.isWhitespace) || (quoteAfterStop && next.isWhitespace) else { continue }
            if character == "." {
                // "Mr. Smith" and "J. R." don't end a sentence.
                let word = current.dropLast().split(whereSeparator: { !$0.isLetter }).last.map(String.init) ?? ""
                if abbreviations.contains(word.lowercased()) { continue }
                if word.count == 1, word != "I", word.first?.isUppercase == true { continue }
            }
            let sentence = current.trimmingCharacters(in: .whitespaces)
            if !sentence.isEmpty { result.append(sentence) }
            current = ""
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { result.append(rest) }
        return result
    }

    /// The opening sentence of a recap, for an outline. A long one is cut at a clause.
    static func lead(_ text: String, limit: Int = 200) -> String {
        guard let first = sentences(text).first else { return "" }
        guard first.count > limit else { return first }
        let window = first.prefix(limit)
        if let comma = window.lastIndex(where: { $0 == "," || $0 == ";" || $0 == "\u{2014}" }),
           window.distance(from: window.startIndex, to: comma) >= limit / 2
        {
            return window[..<comma].trimmingCharacters(in: .whitespaces) + "."
        }
        return trimmed(first, to: limit)
    }
}

// MARK: - Who tells the story

/// Works out a first-person narrator's name. Two checks have to agree. The text: the
/// narrator's name is one people say to their face but that the narration itself almost
/// never uses (the narrator says "I", so "Carl said" doesn't appear, where "Donut said"
/// does). And the model, asked about several passages, has to pick the same name.
enum Narrator {
    /// Read at least this much before looking, and look again after this much more.
    static let minimumRead = 8_000
    static let lookAgainAfter = 20_000
    static let maxTries = 4
    /// How much of the most recent reading is examined.
    static let scanCharacters = 150_000

    struct Name: Equatable {
        let name: String
        /// Times someone is called this to their face.
        let addressed: Int
        /// Times it is said in speech at all, and times the narration uses it.
        let spoken: Int
        let narrated: Int
    }

    struct Evidence: Equatable {
        /// The share of the narration's words (outside speech) that are I, me, my.
        let firstPersonShare: Double
        /// Names people are called to their face, most often first.
        let names: [Name]

        var isFirstPerson: Bool { firstPersonShare >= 0.01 }

        /// Names that could be the narrator's own: said aloud at least as often as the
        /// narration uses them. (A narrator's name does turn up outside speech, in letters,
        /// messages and the like: Carl's is said 31 times and narrated 16 in 150,000
        /// characters of his book, where Donut's is said 33 times and narrated 181.)
        var candidates: [String] {
            guard isFirstPerson else { return [] }
            return names.filter { $0.addressed >= 3 && $0.narrated <= $0.spoken }.prefix(4).map(\.name)
        }
    }

    struct Finding: Equatable {
        let firstPerson: Bool
        let narrator: String?
    }

    /// Words that are capitalised when spoken to someone but aren't their name.
    private static let notNames: Set<String> = [
        "god", "jesus", "christ", "lord", "sir", "madam", "miss", "mister", "mom", "mum", "mommy", "mama",
        "dad", "daddy", "papa", "mother", "father", "doctor", "doc", "captain", "boss", "officer", "professor",
    ]

    private static let firstPersonWords: Set<String> = ["i", "i'm", "i'd", "i've", "i'll", "me", "my", "myself", "mine"]

    /// The text apart: what is said aloud, and the narration around it.
    static func split(_ text: String) -> (speech: [String], narration: String) {
        var doubles = 0
        var singles = 0
        for character in text {
            if character == "\u{201C}" || character == "\"" { doubles += 1 }
            if character == "\u{2018}" { singles += 1 }
        }
        // British books put speech in single quotes.
        let british = singles >= 6 && singles > doubles * 2
        var speech: [String] = []
        var narration = ""
        for paragraph in text.split(separator: "\n") {
            // A line of a written conversation ("Zev: Hello, hello.") is speech, and the
            // name in front of it is a label, not the narration using the name.
            if let written = Pattern.writtenLine,
               let match = written.firstMatch(in: String(paragraph), range: NSRange(paragraph.startIndex..., in: paragraph)),
               let said = Range(match.range(at: 1), in: paragraph)
            {
                speech.append(String(paragraph[said]))
                narration.append(" ")
                continue
            }
            let characters = Array(paragraph)
            var line = ""
            var speaking = false
            var straight = false
            for (i, character) in characters.enumerated() {
                if speaking {
                    let next: Character = i + 1 < characters.count ? characters[i + 1] : " "
                    let closes = british
                        ? character == "\u{2019}" && !next.isLetter
                        : (straight ? character == "\"" : character == "\u{201D}")
                    if closes {
                        speech.append(line)
                        line = ""
                        speaking = false
                    } else {
                        line.append(character)
                    }
                } else if (british && character == "\u{2018}") || (!british && (character == "\u{201C}" || character == "\"")) {
                    speaking = true
                    straight = character == "\""
                } else {
                    narration.append(character)
                }
            }
            // Speech that runs on into the next paragraph has no closing mark.
            if speaking, !line.isEmpty { speech.append(line) }
            narration.append(" ")
        }
        return (speech, narration)
    }

    static func scan(_ text: String) -> Evidence {
        let (speech, narration) = split(text)

        var words = 0
        var mine = 0
        for word in narration.replacingOccurrences(of: "\u{2019}", with: "'").split(whereSeparator: { !($0.isLetter || $0 == "'") }) {
            words += 1
            if firstPersonWords.contains(word.lowercased()) { mine += 1 }
        }

        var addressed: [String: Int] = [:]
        // Only a name said mid-sentence proves it's a name: "Well," and "Thanks," start
        // sentences with a capital too.
        var proven: Set<String> = []
        for line in speech {
            for name in Pattern.captures(Pattern.addressedInside, in: line) {
                addressed[name, default: 0] += 1
                proven.insert(name)
            }
            for name in Pattern.captures(Pattern.addressedFirst, in: line) {
                addressed[name, default: 0] += 1
            }
        }

        let spokenText = speech.joined(separator: "\n")
        let names = addressed
            .filter { proven.contains($0.key) && $0.value >= 2 && !notNames.contains($0.key.lowercased()) }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(8)
            .compactMap { entry -> Name? in
                let spoken = Pattern.count(entry.key, in: spokenText)
                let narrated = Pattern.count(entry.key, in: narration)
                // An ordinary word, seen in lower case more than now and then.
                let lower = Pattern.count(entry.key.lowercased(), in: spokenText) + Pattern.count(entry.key.lowercased(), in: narration)
                guard lower * 4 <= spoken + narrated else { return nil }
                return Name(name: entry.key, addressed: entry.value, spoken: spoken, narrated: narrated)
            }
        return Evidence(firstPersonShare: words == 0 ? 0 : Double(mine) / Double(words), names: Array(names))
    }

    /// The passages that mention the names most, to ask the model about.
    static func passages(_ text: String, about names: [String], limit: Int = 5) -> [String] {
        guard !names.isEmpty else { return [] }
        let scored = RecapText.chunks(text, size: 3_000).enumerated().map { offset, piece in
            (offset: offset, piece: piece, mentions: names.reduce(0) { $0 + Pattern.count($1, in: piece) })
        }
        return scored.filter { $0.mentions > 0 }
            .sorted { ($0.mentions, $1.offset) > ($1.mentions, $0.offset) }
            .prefix(limit)
            .map { $0.piece }
    }

    /// The one name the model's reply picks, or nil when it names none or several.
    static func vote(reply: String, options: [String]) -> String? {
        let range = NSRange(reply.startIndex..., in: reply)
        let named = options.filter { Pattern.whole($0, caseInsensitive: true)?.firstMatch(in: reply, range: range) != nil }
        return named.count == 1 ? named[0] : nil
    }

    /// A name wins with at least two votes and three in every five passages asked.
    static func decide(_ votes: [String?]) -> String? {
        var tally: [String: Int] = [:]
        for vote in votes.compactMap({ $0 }) { tally[vote, default: 0] += 1 }
        guard let best = tally.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
        return best.value >= 2 && best.value * 5 >= votes.count * 3 ? best.key : nil
    }

    private static let instructions = """
    You are a reading companion in a book app for adults. You are given a passage from a \
    published novel told in the first person, and a list of names from it. Decide which \
    name belongs to the narrator, the person saying "I": it is the name other characters \
    use when they speak to the narrator. Reply with that one name only, or None if the \
    passage doesn't show it.
    """

    /// Looks for the narrator's name in the text read so far.
    static func find(in text: String, generate: RecapGenerator) async throws -> Finding {
        let evidence = scan(text)
        let options = evidence.candidates
        guard !options.isEmpty else { return Finding(firstPerson: evidence.isFirstPerson, narrator: nil) }
        var votes: [String?] = []
        for passage in passages(text, about: options) {
            try Task.checkCancellation()
            do {
                let reply = try await generate(instructions, "Names: \(options.joined(separator: ", "))\n\nPassage:\n\(passage)")
                // "None" is the model saying this passage doesn't show it, as it was told
                // it may: no vote either way. (Any other answer that isn't one of the names
                // counts against.)
                let answer = reply.trimmingCharacters(in: CharacterSet.letters.inverted).lowercased()
                if answer != "none" { votes.append(vote(reply: reply, options: options)) }
            } catch let failure as RecapFailure where failure == .declined || failure == .tooLong || failure == .unknown {
                votes.append(nil)
            }
        }
        return Finding(firstPerson: true, narrator: decide(votes))
    }

    /// A name the reader typed, tidied; nil when they left it empty.
    static func clean(_ raw: String) -> String? {
        let name = raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return name.isEmpty ? nil : String(name.prefix(40))
    }
}

// MARK: - Who's who

/// Finds the names in a chapter without the model, and reads the model's one-line
/// description of one.
enum StoryNames {
    /// A name needs this many uses in a chapter, and to act in it twice, to be described.
    static let worthDescribing = 5
    static let actsToDescribe = 2
    static let mostPerChapter = 6
    /// Times the model is asked about a name it hasn't managed to describe.
    static let mostAsks = 2
    /// How much of a chapter the model is shown when asked who someone is.
    static let excerptCharacters = 2_400

    /// How a name is used in a chapter.
    struct Mention: Equatable {
        /// Times it appears.
        var uses = 0
        /// Times it does something or is spoken to: "Mongo screeched", "said Zev",
        /// "Run, Carl!". A book's capitalised terms (spells, classes, places) are named
        /// just as often, but they don't act, so only names that do are described.
        var acts = 0
    }

    private static let notNames: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "january", "february", "march", "april", "june", "july", "august", "september", "october",
        "november", "december", "god", "jesus", "christ", "mr", "mrs", "ms", "dr", "sir", "madam",
        "english", "american", "british", "french", "german", "spanish", "chapter",
        // A chapter that is mostly one person talking has "He nodded" far more than "he".
        "he", "she", "they", "we", "you", "it", "his", "her", "their", "our", "your", "its",
        "this", "that", "these", "those", "there", "then", "everyone", "someone", "nobody",
        // "Let's", "What's", "Here's" look like something belonging to a Let, a What, a Here.
        "let", "what", "who", "here", "where", "how", "when", "why",
    ]

    /// Verbs after a name that show it acting. Any verb ending in "ed" counts too.
    private static let actions: Set<String> = [
        "said", "says", "asked", "ran", "went", "came", "took", "stood", "sat", "shook", "saw", "knew",
        "thought", "told", "gave", "got", "made", "left", "held", "kept", "felt", "heard", "began",
        "spoke", "woke", "fell", "threw", "grew", "led", "met", "shot", "hit", "bit", "leapt", "swung",
        "flew", "drew", "rose", "wore", "brought", "caught", "let", "put", "cut", "lay", "slept",
        // "Odette had said", "Grimaldi was more than the owner": people who are talked
        // about rather than present still do things.
        "was", "had", "would", "could", "did",
    ]

    /// Verbs before a name that show it speaking: "said Zev".
    private static let speaking: Set<String> = [
        "said", "says", "asked", "asks", "replied", "shouted", "whispered", "yelled", "muttered", "cried",
        "called", "answered", "growled", "snapped", "added", "continued",
    ]

    /// The names in a chapter: capitalised words that act, or that stand alone in the
    /// middle of a sentence, at least twice, and aren't ordinary words (seen in lower case).
    /// Words that only ever appear inside a longer title ("Artist Alley Mogul") don't count.
    static func find(in text: String) -> [String: Mention] {
        guard let capitalised = Pattern.capitalised else { return [:] }
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var lower: [String: Int] = [:]
        Pattern.lowercase?.enumerateMatches(in: text, range: all) { match, _, _ in
            if let match { lower[ns.substring(with: match.range), default: 0] += 1 }
        }
        let matches = capitalised.matches(in: text, range: all)
        let words = matches.map { ns.substring(with: $0.range) }

        // A capital after these starts a sentence or a line of speech, which proves nothing.
        let openers = CharacterSet(charactersIn: ".!?\u{2026}\u{201C}\u{201D}\"\u{2018}(:\u{2014}\u{2013}").union(.newlines)
        let inside: [Bool] = matches.map { match in
            var i = match.range.location - 1
            while i >= 0, let scalar = UnicodeScalar(ns.character(at: i)), scalar == " " || scalar == "\u{00A0}" { i -= 1 }
            guard i >= 0, let before = UnicodeScalar(ns.character(at: i)) else { return false }
            return !openers.contains(before)
        }
        func ordinary(_ word: String) -> Bool { lower[word.lowercased()] != nil }
        /// Whether two capitalised words sit side by side with one space between.
        func joined(_ a: Int, _ b: Int) -> Bool {
            let end = matches[a].range.location + matches[a].range.length
            return matches[b].range.location == end + 1 && ns.character(at: end) == 32
        }

        var found: [String: Mention] = [:]
        var evidence: [String: Int] = [:]
        for (i, match) in matches.enumerated() {
            let word = words[i]
            found[word, default: Mention()].uses += 1
            // Part of a longer title? A sentence's first word ("Then Mordecai") isn't one.
            let titleBefore = i > 0 && joined(i - 1, i) && inside[i - 1] && !ordinary(words[i - 1])
            let titleAfter = i + 1 < matches.count && joined(i, i + 1) && !ordinary(words[i + 1])
            let after = Self.word(in: ns, after: match.range.location + match.range.length)
            let before = Self.word(in: ns, before: match.range.location)
            let end = match.range.location + match.range.length
            // "Odette's advice", and a line of a written conversation: "Zev: Hello, hello."
            let owns = end + 1 < ns.length && (ns.character(at: end) == 0x2019 || ns.character(at: end) == 39)
                && ns.character(at: end + 1) == 115
            var lineStart = match.range.location - 1
            while lineStart >= 0, ns.character(at: lineStart) == 32 { lineStart -= 1 }
            // ("Strength: 20" is a line of a list, not of a conversation.)
            let writes = end + 2 < ns.length && ns.character(at: end) == 58 && ns.character(at: end + 1) == 32
                && (UnicodeScalar(ns.character(at: end + 2)).map { CharacterSet.letters.contains($0) } ?? false)
                && (lineStart < 0 || ns.character(at: lineStart) == 10)
            let acted = !titleAfter
                && ((after.count >= 4 && after.hasSuffix("ed")) || actions.contains(after) || speaking.contains(before)
                    || (!(i > 0 && joined(i - 1, i)) && (owns || writes)))
            if acted { found[word, default: Mention()].acts += 1 }
            if acted || (inside[i] && !titleBefore && !titleAfter) { evidence[word, default: 0] += 1 }
        }
        // Spoken to by name: "Get down, Carl!"
        for name in Pattern.captures(Pattern.addressedInside, in: text) where found[name] != nil {
            found[name, default: Mention()].acts += 1
            evidence[name, default: 0] += 1
        }
        return found.filter { name, mention in
            (evidence[name] ?? 0) >= 2
                && (lower[name.lowercased()] ?? 0) * 4 <= mention.uses
                && !notNames.contains(name.lowercased())
        }
    }

    /// The lower-case word straight after `location` (one space on), or "".
    private static func word(in text: NSString, after location: Int) -> String {
        guard location + 1 < text.length, text.character(at: location) == 32 else { return "" }
        var end = location + 1
        while end < text.length, let scalar = UnicodeScalar(text.character(at: end)), CharacterSet.lowercaseLetters.contains(scalar) { end += 1 }
        return text.substring(with: NSRange(location: location + 1, length: end - location - 1))
    }

    /// The lower-case word straight before `location` (one space back), or "".
    private static func word(in text: NSString, before location: Int) -> String {
        guard location >= 2, text.character(at: location - 1) == 32 else { return "" }
        var start = location - 1
        while start > 0, let scalar = UnicodeScalar(text.character(at: start - 1)), CharacterSet.lowercaseLetters.contains(scalar) { start -= 1 }
        return text.substring(with: NSRange(location: start, length: location - 1 - start))
    }

    /// The names from `known` that appear in a passage, most used first.
    static func present(in passage: String, known: Set<String>) -> [String] {
        var counts: [String: Int] = [:]
        for word in Pattern.captures(Pattern.capitalised, in: passage) where known.contains(word) {
            counts[word, default: 0] += 1
        }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    /// Names from `known` that a reader's question mentions, however they typed the capitals.
    static func mentioned(in question: String, known: Set<String>) -> [String] {
        let range = NSRange(question.startIndex..., in: question)
        return known.filter { Pattern.whole($0, caseInsensitive: true)?.firstMatch(in: question, range: range) != nil }.sorted()
    }

    /// The paragraphs of a chapter that mention a name, from its first on, up to `limit`
    /// characters: what the model reads to say who it is.
    static func excerpt(about name: String, in text: String, limit: Int = excerptCharacters) -> String {
        guard let regex = Pattern.whole(name) else { return "" }
        var parts: [String] = []
        var size = 0
        for raw in text.split(whereSeparator: \.isNewline) where raw.contains(name) {
            let paragraph = raw.trimmingCharacters(in: .whitespaces)
            guard regex.firstMatch(in: paragraph, range: NSRange(paragraph.startIndex..., in: paragraph)) != nil else { continue }
            if size + paragraph.count > limit {
                if parts.isEmpty { parts.append(RecapText.trimmed(paragraph, to: limit)) }
                break
            }
            parts.append(paragraph)
            size += paragraph.count + 1
        }
        return parts.joined(separator: "\n")
    }

    /// The model's one line on who a name is, tidied; nil when it didn't say.
    static func description(from reply: String, name: String) -> String? {
        let first = reply.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t-*\u{2022}\"\u{201C}\u{201D}")) }
            .first(where: { !$0.isEmpty })
        guard var line = first?.replacingOccurrences(of: "**", with: "") else { return nil }
        // "Donut: Carl's cat", "Donut is Carl's cat", "Donut - Carl's cat"
        for lead in ["\(name): ", "\(name) is ", "\(name) was ", "\(name) - ", "\(name) \u{2013} ", "\(name) \u{2014} ", "\(name), "]
            where line.lowercased().hasPrefix(lead.lowercased())
        {
            line = String(line.dropFirst(lead.count))
            break
        }
        let lowered = line.lowercased()
        let unsure = ["unknown", "not mentioned", "not shown", "unclear", "no information", "not specified", "not clear", "doesn't say", "does not say"]
        guard line.count >= 3, !RecapText.looksLikeRefusal(line), !unsure.contains(where: { lowered.contains($0) }) else { return nil }
        return RecapText.trimmed(line, to: 140)
    }
}

// MARK: - The story in outline

/// The story in outline: the opening sentence of each chapter's recap. Taken from the
/// recaps as they stand rather than written by the model, which, asked to shorten several
/// recaps into one, mostly copies them out.
enum StoryDigest {
    static func outline(_ recaps: [String], budget: Int) -> String {
        let leads = recaps.map { RecapText.lead($0) }.filter { !$0.isEmpty }
        let size = leads.reduce(0) { $0 + $1.count + 1 }
        guard size > budget, budget > 0 else { return leads.joined(separator: " ") }
        // Too many for the room: keep every few, counted back from the newest.
        let step = Int((Double(size) / Double(budget)).rounded(.up))
        return leads.enumerated()
            .filter { (leads.count - 1 - $0.offset) % step == 0 }
            .map { $0.element }
            .joined(separator: " ")
    }
}

// MARK: - Earlier books in the series

/// What a book's recaps know from the earlier books of its series that were read in the
/// app on this phone: who the people are, who tells the story, and how the last book
/// went. It is read from those books' saved recaps each time and never copied, so it
/// holds only what the reader read of them.
struct SeriesMemory: Equatable {
    static let previouslyBudget = 600

    /// Who's who from the earlier books, each line saying which book it is known from.
    var names: [String: String] = [:]
    /// The narrator of the most recent earlier book that has one.
    var narrator: String?
    /// How the book just before this one went, for the question box.
    var previously = ""

    /// - Parameter books: the earlier books, first in the series first.
    static func gather(_ books: [(title: String, cache: RecapCache)]) -> SeriesMemory {
        var memory = SeriesMemory()
        for (title, cache) in books {
            for (name, entry) in cache.names ?? [:] {
                guard let about = entry.about, !about.isEmpty else { continue }
                // A later book's word on someone replaces an earlier book's.
                memory.names[name] = about + (about.hasSuffix(".") ? "" : ".") + " Known from \(title)."
            }
            if let narrator = cache.cast?.narrator { memory.narrator = narrator }
        }
        if let last = books.last {
            let story = closing(of: last.cache)
            if !story.isEmpty { memory.previously = "In \(last.title): \(story)" }
        }
        return memory
    }

    /// A book in outline, from its chapter recaps.
    static func closing(of cache: RecapCache) -> String {
        let narrator = cache.cast?.narrator
        let recaps = cache.chapters.keys.sorted().compactMap { cache.chapters[$0]?.summary }
        return StoryDigest.outline(recaps.map { RecapText.naming($0, narrator: narrator) }, budget: previouslyBudget)
    }
}

// MARK: - What a recap is told

/// What one chapter's recap is told about what came before it.
struct StoryContext: Equatable {
    static let beforeBudget = 300
    static let namesBudget = 700
    static let mostNames = 8

    /// The first-person narrator's name, when known.
    var narrator: String?
    /// The previous chapter's title and how its recap begins. Only the chapter's opening
    /// passage is given it.
    var before = ""
    /// Who's who: every known name and its line. Only those in the passage are used.
    var names: [String: String] = [:]

    /// The background handed over with a passage. Empty when nothing is known yet.
    func background(for passage: String, opening: Bool) -> String {
        var lines: [String] = []
        if let narrator {
            lines.append("The narrator, who says \"I\", is \(narrator). Call the narrator \(narrator).")
        }
        if opening, !before.isEmpty { lines.append("Just before this: \(before)") }
        var who: [String] = []
        var size = 0
        for name in StoryNames.present(in: passage, known: Set(names.keys)).prefix(Self.mostNames) {
            guard let about = names[name], size + about.count <= Self.namesBudget else { continue }
            who.append("- \(name): \(about)")
            size += about.count
        }
        if !who.isEmpty { lines.append("Who's who:\n" + who.joined(separator: "\n")) }
        return lines.joined(separator: "\n")
    }

    /// A reply without the sentences that retell "Just before this" instead of the
    /// passage: ones made mostly of the background's words and hardly any of the passage's.
    func withoutRetelling(_ reply: String, passage: String) -> String {
        guard !before.isEmpty else { return reply }
        let told = Self.words(before)
        let here = Self.words(passage)
        let sentences = RecapText.sentences(reply)
        let kept = sentences.filter { sentence in
            let words = Self.words(sentence)
            guard words.count >= 4 else { return true }
            let fromBackground = Double(words.intersection(told).count) / Double(words.count)
            let fromPassage = Double(words.intersection(here).count) / Double(words.count)
            return !(fromBackground >= 0.6 && fromPassage < 0.5)
        }
        return kept.isEmpty || kept.count == sentences.count ? reply : kept.joined(separator: " ")
    }

    /// The longer words of a text, which carry what it is about.
    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split(whereSeparator: { !$0.isLetter }).filter { $0.count >= 5 }.map(String.init))
    }
}
