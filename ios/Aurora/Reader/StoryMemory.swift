import Foundation

// What a recap is told about the story before its own pages. The on-device model can take
// in only a few pages at once, so a chapter can't be handed the book so far. Instead it
// gets three small things, all made from pages the reader has already read:
//
//   - who's who: the named people and places in the passage, each described from the
//     chapter where they first mattered, and where they were last seen (so someone who
//     comes back after thirty chapters is still known);
//   - the story so far: a digest of the earlier chapters, built in layers from their recaps;
//   - the recap of the chapter just before, and the narrator's name;
//   - from earlier books of the same series read in the app: their who's who, their
//     narrator, and how the last one went (`SeriesMemory`).
//
// Guards against one mistake growing into many: every who's-who fact comes from a single
// chapter's own text, never from another recap; the digest is rebuilt from the chapter
// recaps whenever one of them changes, rather than edited in place; and the recap itself
// is still told to report only what its own passage says.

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
                votes.append(vote(reply: reply, options: options))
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
/// descriptions of them.
enum StoryNames {
    /// A name needs this many uses in a chapter to be described.
    static let worthDescribing = 3
    static let mostPerChapter = 12
    static let mostPerQuestion = 6
    /// Times the model is asked about a name it hasn't managed to describe.
    static let mostAsks = 2

    private static let notNames: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "january", "february", "march", "april", "june", "july", "august", "september", "october",
        "november", "december", "god", "jesus", "christ", "mr", "mrs", "ms", "dr", "sir", "madam",
        "english", "american", "british", "french", "german", "spanish", "chapter",
    ]

    /// Capitalised words used mid-sentence at least twice and never seen in lower case:
    /// people, places and things with names, with how often each appears.
    static func find(in text: String) -> [String: Int] {
        guard let capitalised = Pattern.capitalised else { return [:] }
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var lower: Set<String> = []
        Pattern.lowercase?.enumerateMatches(in: text, range: all) { match, _, _ in
            if let match { lower.insert(ns.substring(with: match.range)) }
        }
        // A capital after these starts a sentence or a line of speech, which proves nothing.
        let openers = CharacterSet(charactersIn: ".!?\u{2026}\u{201C}\u{201D}\"\u{2018}(:\u{2014}\u{2013}").union(.newlines)
        var total: [String: Int] = [:]
        var inside: [String: Int] = [:]
        capitalised.enumerateMatches(in: text, range: all) { match, _, _ in
            guard let match else { return }
            let word = ns.substring(with: match.range)
            total[word, default: 0] += 1
            var i = match.range.location - 1
            while i >= 0, let scalar = UnicodeScalar(ns.character(at: i)), scalar == " " || scalar == "\u{00A0}" { i -= 1 }
            guard i >= 0, let before = UnicodeScalar(ns.character(at: i)), !openers.contains(before) else { return }
            inside[word, default: 0] += 1
        }
        return total.filter { name, _ in
            (inside[name] ?? 0) >= 2 && !lower.contains(name.lowercased()) && !notNames.contains(name.lowercased())
        }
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

    /// Reads "Name: who they are" lines from the model's reply, for the names asked about.
    static func parseDescriptions(_ reply: String, names: [String]) -> [String: String] {
        var result: [String: String] = [:]
        // List marks the model may put in front: "- ", "1. ", "* ".
        let marks = CharacterSet(charactersIn: " \t-*\u{2022}0123456789.)")
        for raw in reply.split(whereSeparator: \.isNewline) {
            let line = String(Substring(raw.unicodeScalars.drop(while: { marks.contains($0) })))
                .replacingOccurrences(of: "**", with: "")
            guard let separator = line.range(of: ": ") ?? line.range(of: " - ") ?? line.range(of: " \u{2013} ") ?? line.range(of: " \u{2014} ") else { continue }
            let key = line[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
            guard let name = names.first(where: { $0.caseInsensitiveCompare(key) == .orderedSame }), result[name] == nil else { continue }
            let about = line[separator.upperBound...].trimmingCharacters(in: .whitespaces)
            let lowered = about.lowercased()
            guard about.count >= 3, !RecapText.looksLikeRefusal(about),
                  !["not mentioned", "not shown", "unknown", "unclear", "no information", "not specified"].contains(where: { lowered.contains($0) })
            else { continue }
            result[name] = RecapText.trimmed(about, to: 160)
        }
        return result
    }
}

// MARK: - The story so far

/// The digest of earlier chapters is layered: every six chapter recaps are merged into one
/// digest, every six of those into a wider one, and so on, so a long book still fits in a
/// few sentences and each digest is made from the ones below it, not from the last digest.
enum StoryDigest {
    static let blockSize = 6

    /// Names a digest in the cache: its layer and which group of that layer.
    static func key(level: Int, group: Int) -> String { "\(level):\(group)" }

    /// A fingerprint of what a digest was made from. When a recap under it is redone the
    /// fingerprint changes and the digest is made again. (FNV-1a; Swift's own hashes change
    /// from launch to launch.)
    static func basis(_ members: [String]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for member in members {
            for byte in member.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            hash ^= 0xff
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    /// When the model won't merge them: the first sentence of each.
    static func fallback(_ members: [String]) -> String {
        members.map { RecapText.trimmed($0, to: 140) }.joined(separator: " ")
    }

    /// Fits the digest into `budget` characters: the widest digests (`top`, the oldest
    /// story) share what's left after a sentence each from the newer pieces (`rest`).
    static func fit(top: [String], rest: [String], budget: Int) -> String {
        let all = top + rest
        if all.reduce(0, { $0 + $1.count + 1 }) <= budget { return all.joined(separator: " ") }
        let restText = rest.map { RecapText.trimmed($0, to: 110) }
        let left = budget - restText.reduce(0) { $0 + $1.count + 1 }
        let cap = max(90, left / max(1, top.count))
        return (top.map { RecapText.trimmed($0, to: cap) } + restText).joined(separator: " ")
    }
}

// MARK: - Earlier books in the series

/// What a book's recaps know from the earlier books of its series that were read in the
/// app on this phone: who the people are, who tells the story, and how the last book left
/// things. It is read from those books' saved recaps each time and never copied, so it
/// holds only what the reader read of them.
struct SeriesMemory: Equatable {
    static let previouslyBudget = 350

    /// Who's who from the earlier books, each line saying which book it is known from.
    var names: [String: String] = [:]
    /// The narrator of the most recent earlier book that has one.
    var narrator: String?
    /// How the book just before this one went.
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

    /// A book in a few sentences: its widest digests, and its last chapter's recap.
    static func closing(of cache: RecapCache) -> String {
        var top: [(group: Int, summary: String)] = []
        var level = 0
        for (key, digest) in cache.digests ?? [:] {
            let parts = key.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { continue }
            if parts[0] > level {
                level = parts[0]
                top = []
            }
            if parts[0] == level { top.append((parts[1], digest.summary)) }
        }
        let arc = top.sorted { $0.group < $1.group }.map { $0.summary }
        let ending = cache.chapters.keys.max().flatMap { cache.chapters[$0]?.summary }
        let narrator = cache.cast?.narrator
        return StoryDigest.fit(
            top: arc.map { RecapText.naming($0, narrator: narrator) },
            rest: ending.map { [RecapText.naming($0, narrator: narrator)] } ?? [],
            budget: previouslyBudget
        )
    }
}

/// What one chapter's recap is told about everything before it.
struct StoryContext: Equatable {
    static let earlierBudget = 1_200
    static let beforeBudget = 450
    static let namesBudget = 700
    static let mostNames = 8

    /// The first-person narrator's name, when known.
    var narrator: String?
    /// How the book before this one in the series went, when it was read in the app.
    var previously = ""
    /// The digest of the chapters before the previous one.
    var earlier = ""
    /// The previous chapter's title and recap.
    var before = ""
    /// Who's who: every known name and its line. Only those in the passage are used.
    var names: [String: String] = [:]

    /// The background handed over with a passage: the story so far, and the people and
    /// places that passage mentions. Empty at the start of a book.
    func background(for passage: String) -> String {
        var lines: [String] = []
        if let narrator {
            lines.append("The narrator, who says \"I\", is \(narrator). Call the narrator \(narrator).")
        }
        if !previously.isEmpty { lines.append("Earlier in the series: \(previously)") }
        if !earlier.isEmpty { lines.append("The story so far: \(earlier)") }
        if !before.isEmpty { lines.append("Just before this: \(before)") }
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
}
