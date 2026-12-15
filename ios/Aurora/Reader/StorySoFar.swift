import CryptoKit
import Foundation
import Observation
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// The Story So Far: short recaps of the chapters the reader has finished, plus the current
// chapter up to where they are, and questions about the story so far. Everything runs on the
// phone with Apple Intelligence (the Foundation Models framework, iOS 26+). The book's text
// never leaves the device, and the model only ever sees pages the reader has already read.
//
// Recaps are made ahead of time while the book is open (RecapWorker), in reading order and
// saved on the phone piece by piece. Each chapter is recapped from its own text, told who
// the people in it are and who tells the story (StoryMemory).

// MARK: - What the model may see

/// The book's text up to the reader's place, chapter by chapter. Built by ReaderModel from
/// the saved reading position (not a page they're only peeking at), so it can't spoil.
struct StorySource {
    struct Chapter {
        let index: Int
        let title: String
        let text: String
        /// False for the chapter the reader is in the middle of.
        let complete: Bool
        /// Characters of `text`, counted once.
        let length: Int

        init(index: Int, title: String, text: String, complete: Bool, length: Int? = nil) {
            self.index = index
            self.title = title
            self.text = text
            self.complete = complete
            self.length = length ?? text.count
        }
    }

    let bookKey: String
    let bookTitle: String
    let chapters: [Chapter]
    /// 0...100, the reading position the text stops at.
    let readPercent: Double
    /// "Only from the 112 pages you've read", or a percent when pages aren't known.
    let limitLabel: String
    /// Earlier books of the same series that are on this phone, first in the series first.
    /// Their saved recaps tell this book's recaps who people are (`SeriesMemory`).
    var earlierBooks: [EarlierBook] = []

    struct EarlierBook: Equatable {
        let bookKey: String
        let title: String
    }
}

// MARK: - Why a recap didn't happen

/// What went wrong, in the terms that decide what to do next: split the text, wait, or stop.
enum RecapFailure: String, Codable, Error, Equatable {
    /// The safety filter blocked the passage, or the model answered that it won't help.
    case declined
    /// More text than the model can take at once.
    case tooLong
    /// Rate limited, timed out or the model is still loading: worth another go shortly.
    case busy
    /// Apple Intelligence is off, still downloading or missing on this phone.
    case unavailable
    /// The book's language isn't one the model handles.
    case language
    case unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RecapFailure(rawValue: raw) ?? .unknown
    }

    static func classify(_ error: Error) -> RecapFailure {
        (error as? RecapFailure) ?? named(String(reflecting: error))
    }

    /// Sorts an error by the name of its case. The framework has one error type on iOS 26
    /// (`LanguageModelSession.GenerationError`) and another from iOS 27
    /// (`LanguageModelError`); their case names say the same things in slightly different
    /// words, so this reads the name and works with both. The model call sorts both types
    /// by case first; this is for whatever is left.
    static func named(_ description: String) -> RecapFailure {
        // "guardrailViolation(Context(debugDescription: ...))": only the part before the
        // payload is the case name; the payload's wording can be anything.
        let name = description.prefix(while: { $0 != "(" }).lowercased()
        if name.contains("guardrail") || name.contains("refusal") { return .declined }
        if name.contains("contextwindow") || name.contains("contextsize") { return .tooLong }
        if name.contains("ratelimited") || name.contains("timeout") || name.contains("concurrentrequests")
            || name.contains("assetsunavailable") { return .busy }
        if name.contains("unsupportedlanguage") { return .language }
        // The iOS 27 error describes itself with a sentence and no case name ("May contain
        // unsafe content", "Content contains 11451 tokens, which exceeds the maximum allowed
        // context size of 8192."), so its wording is the last thing to go on.
        if name.contains("unsafe content") { return .declined }
        if name.contains("context size") { return .tooLong }
        return .unknown
    }

    /// What the reader is told on the chapter's card.
    var message: String {
        switch self {
        case .declined:
            return "Apple Intelligence wouldn't recap this one."
        case .tooLong, .unknown:
            return "Apple Intelligence couldn't recap this one."
        case .busy:
            return "Apple Intelligence is busy right now."
        case .unavailable:
            if case .unavailable(let why) = StorySoFar.availability { return why }
            return "Apple Intelligence isn't available right now."
        case .language:
            return "Apple Intelligence can't recap books in this language yet."
        }
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
extension RecapFailure {
    init(_ error: LanguageModelSession.GenerationError) {
        switch error {
        case .guardrailViolation, .refusal: self = .declined
        case .exceededContextWindowSize: self = .tooLong
        case .rateLimited, .concurrentRequests, .assetsUnavailable: self = .busy
        case .unsupportedLanguageOrLocale: self = .language
        default: self = RecapFailure.named(String(reflecting: error))
        }
    }

    /// The errors the framework throws from iOS 27.
    @available(iOS 27.0, *)
    init(_ error: LanguageModelError) {
        switch error {
        case .guardrailViolation, .refusal: self = .declined
        case .contextSizeExceeded: self = .tooLong
        case .rateLimited, .timeout: self = .busy
        case .unsupportedLanguageOrLocale: self = .language
        default: self = RecapFailure.named(String(reflecting: error))
        }
    }
}
#endif

// MARK: - Cache

/// Recaps already made, on the device in `Recaps/<hash of the book key>.json`.
struct RecapCache: Codable {
    struct Entry: Codable, Equatable {
        let title: String
        let summary: String
        /// Characters of text the summary covers; a partial chapter is redone once it grows.
        let length: Int
        /// True when a passage the model wouldn't recap was left out.
        var hasGaps: Bool?
        /// True when it was made knowing who's who (`StoryContext`). A recap made on its
        /// own still shows, and is made again in reading order.
        var informed: Bool?
        /// The narrator's name it was written with.
        var narrator: String?
        /// How it was made (`RecapText.recipe`); none for the first recipe. A recap made
        /// the old way still shows while it is made again.
        var recipe: Int?
    }

    /// A named person, place or thing in the who's who.
    struct Name: Codable, Equatable {
        /// Who or what it is, in a few words from the chapter where it first mattered.
        var about: String?
        /// The chapter `about` came from. It is only used for chapters after that one.
        var aboutFrom: Int?
        /// The chapters it appears in, in order.
        var chapters: [Int] = []
        /// Times the model has been asked who this is.
        var asked: Int?
        /// How often it is named, and acts, in each chapter gone through.
        var tally: [Int: Tally]?
        /// How often it had been named when the model was last asked who it is. It is
        /// asked again once that has doubled.
        var weighed: Int?
        /// How often it had been named when `about` was written.
        var aboutUses: Int?
        /// What `about` says, one claim at a time, each one given by two readings and
        /// backed by the book. A line from before there were claims has none.
        var claims: [String]?
        /// The chapter each claim was settled in, in step with `claims`.
        var claimsFrom: [Int]?

        struct Tally: Codable, Equatable {
            var uses: Int
            var acts: Int
        }

        /// Who or what it is as a chapter may be told: only what was settled in the chapters
        /// before it, so nothing learned later is let slip.
        func line(before index: Int) -> String? {
            if let claims, let claimsFrom, claims.count == claimsFrom.count {
                return StoryNames.line(zip(claims, claimsFrom).filter { $0.1 < index }.map(\.0))
            }
            guard let about, let aboutFrom, aboutFrom < index else { return nil }
            return about
        }

        /// Uses and acts in every chapter so far.
        var total: Tally {
            (tally ?? [:]).values.reduce(Tally(uses: 0, acts: 0)) { Tally(uses: $0.uses + $1.uses, acts: $0.acts + $1.acts) }
        }
    }

    /// Who tells the story.
    struct Cast: Codable, Equatable {
        var narrator: String?
        /// The reader typed the name (or said there isn't one); never looked for again.
        var chosenByReader: Bool?
        var firstPerson: Bool?
        /// Characters read when it was last looked for, and how often it has been.
        var scanned = 0
        var tries = 0
    }

    /// The recap of one piece of a chapter, kept until the chapter's own recap is final, so
    /// a long chapter picks up where it stopped and the chapter being read only needs its
    /// new pages recapped. No summary means the model wouldn't recap the piece.
    struct Piece: Codable, Equatable {
        let summary: String?
        /// True when part of the piece had to be left out.
        var hasGaps: Bool?
    }

    /// A chapter that couldn't be recapped, so it isn't tried again on every open.
    struct Failure: Codable, Equatable {
        /// Characters of text that were tried; more text since then means a fresh start.
        let length: Int
        var attempts: Int
        var reason: RecapFailure
    }

    var chapters: [Int: Entry] = [:]
    /// Pieces by chapter, then by `RecapText.pieceKey`. (Optional so older files decode.)
    var pieces: [Int: [String: Piece]]?
    var failures: [Int: Failure]?
    /// The who's who, by name.
    var names: [String: Name]?
    /// Characters of each finished chapter that have been gone through for names.
    var indexed: [Int: Int]?
    var cast: Cast?

    static let directory = LibraryStore.rootDirectory.appendingPathComponent("Recaps", isDirectory: true)

    static func url(for bookKey: String) -> URL {
        let digest = SHA256.hash(data: Data(bookKey.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(digest).json")
    }

    static func load(bookKey: String) -> RecapCache {
        guard let data = try? Data(contentsOf: url(for: bookKey)),
              let cache = try? JSONDecoder().decode(RecapCache.self, from: data) else { return RecapCache() }
        return cache
    }

    func save(bookKey: String) {
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: Self.url(for: bookKey), options: .atomic) }
    }
}

// MARK: - Splitting text for a small model

enum RecapText {
    /// The on-device model's context window is 4,096 tokens for instructions, prompt and
    /// answer together, at three to four characters a token in English. 6,000 characters
    /// is about 1,500 to 2,000 tokens, which leaves room. Text that still doesn't fit
    /// (other scripts run near one character a token) is split again when the model says so.
    static let chunkCharacters = 6_000
    /// Front matter, a title page or an epigraph isn't worth a recap.
    static let minimumCharacters = 400
    /// A piece the model won't take is halved and tried again, down to about this size.
    static let smallestPiece = 1_200
    /// How much recap text goes into one merge.
    static let mergeBudget = 5_000
    /// Pieces' recaps that together are no longer than this are the chapter's recap as
    /// they stand.
    static let shortRecap = 500
    /// How many sentences of its pieces' recaps a chapter's recap keeps.
    static let keptSentences = 5
    /// A chapter's recap that is still longer than this after merging gives way to an
    /// outline of its pieces.
    static let recapLimit = 1_200

    /// Splits at paragraph or sentence ends near `size`, never mid-word. Every piece but the
    /// last depends only on the text before its end, so a chapter the reader is part-way
    /// through shares its earlier pieces with the same chapter read further.
    static func chunks(_ text: String, size: Int = chunkCharacters) -> [String] {
        var result: [String] = []
        var rest = Substring(text)
        while rest.count > size {
            let window = rest.prefix(size)
            let half = window.index(window.startIndex, offsetBy: size / 2)
            // Cut just after a break in the second half of the window, else at the window's end.
            func after(_ i: Substring.Index?) -> Substring.Index? {
                guard let i, i >= half else { return nil }
                return window.index(after: i)
            }
            let cut = after(window.lastIndex(of: "\n"))
                ?? after(window.lastIndex(where: { $0 == "." || $0 == "!" || $0 == "?" }))
                ?? after(window.lastIndex(of: " "))
                ?? window.endIndex
            let piece = rest[..<cut].trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { result.append(piece) }
            rest = rest[cut...]
        }
        let last = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty { result.append(last) }
        return result
    }

    /// Names a piece in the cache: where it sits in the chapter and how long it is. The
    /// last piece of a part-read chapter gets a new name as it grows, so it is redone.
    /// A piece recapped knowing who's who is kept apart from one recapped alone.
    /// Goes up when the way recaps are made changes enough that saved ones should be made
    /// again: 2 = merges pick the pieces' sentences instead of rewriting them, and the
    /// recap instructions carry worked examples.
    static let recipe = 2

    static func pieceKey(_ index: Int, _ piece: String, informed: Bool = false) -> String {
        "\(index):\(piece.count)\(informed ? "+" : "")r\(recipe)"
    }

    /// Two or three smaller pieces of a piece the model wouldn't take, or none when it is
    /// already small.
    static func halves(_ piece: String) -> [String] {
        let count = piece.count
        guard count >= smallestPiece * 2 else { return [] }
        let parts = chunks(piece, size: count / 2 + 200)
        return parts.count > 1 ? parts : []
    }

    static func numberWord(_ number: Int) -> String {
        ["zero", "one", "two", "three", "four", "five", "six"].indices.contains(number)
            ? ["zero", "one", "two", "three", "four", "five", "six"][number] : String(number)
    }

    /// The sentences the model chose, from a reply such as "1, 4, 7, 9, 12": their places
    /// in order, each once. Nil when the reply isn't a usable choice: no numbers, numbers
    /// that aren't there, far fewer than asked for, or nearly all of them.
    static func chosen(_ reply: String, of count: Int, keeping: Int) -> [Int]? {
        let numbers = reply.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard !numbers.isEmpty, numbers.allSatisfy({ (1 ... count).contains($0) }) else { return nil }
        let places = Array(Set(numbers)).sorted().map { $0 - 1 }
        guard places.count >= max(2, keeping - 2), places.count <= keeping + 2 else { return nil }
        return places
    }

    /// `keeping` sentences taken evenly from the parts without asking the model: each
    /// part's first in turn, then each part's last, and the chapter's last always.
    static func spread(_ parts: [[String]], keeping: Int) -> [String] {
        var picked = Set<[Int]>()
        if let last = parts.indices.last(where: { !parts[$0].isEmpty }) { picked.insert([last, parts[last].count - 1]) }
        for pass in 0 ..< 2 {
            for (index, part) in parts.enumerated() where !part.isEmpty && picked.count < keeping {
                picked.insert([index, pass == 0 ? 0 : part.count - 1])
            }
        }
        return picked.sorted { ($0[0], $0[1]) < ($1[0], $1[1]) }.map { parts[$0[0]][$0[1]] }
    }

    /// Consecutive recaps grouped so each group fits one merge.
    static func groups(_ parts: [String], budget: Int = mergeBudget) -> [[String]] {
        var groups: [[String]] = []
        var size = 0
        for part in parts {
            if let last = groups.indices.last, size + part.count <= budget, groups[last].count < 8 {
                groups[last].append(part)
                size += part.count
            } else {
                groups.append([part])
                size = part.count
            }
        }
        return groups
    }

    /// Whether the model answered with an apology instead of a recap. With the relaxed
    /// safety setting it doesn't throw for a passage it won't handle; it says so in words.
    static func looksLikeRefusal(_ reply: String) -> Bool {
        let text = reply.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        guard !text.isEmpty else { return true }
        guard text.count < 320 else { return false }
        let openers = [
            "i'm sorry", "i am sorry", "sorry,", "i apologize", "i can't", "i cannot", "i can not",
            "i'm unable", "i am unable", "i'm not able", "i am not able", "as an ai", "unfortunately, i",
        ]
        if openers.contains(where: { text.hasPrefix($0) }) { return true }
        let phrases = [
            "can't assist with", "cannot assist with", "can't help with", "cannot help with",
            "can't fulfill", "cannot fulfill", "unsafe content", "can't summarize", "cannot summarize",
            "unable to summarize", "can't provide a summary", "cannot provide a summary",
        ]
        return phrases.contains(where: { text.contains($0) })
    }

    /// The last `characters` of the text read so far, for answering questions about "now".
    static func tail(_ text: String, characters: Int) -> String {
        text.count <= characters ? text : String(text.suffix(characters))
    }
}

// MARK: - Availability

enum StorySoFar {
    enum Availability: Equatable {
        case available
        /// Turned off, still downloading, or the phone can't run it; the text says which.
        case unavailable(String)
    }

    static var availability: Availability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(.appleIntelligenceNotEnabled):
                return .unavailable("Turn on Apple Intelligence in Settings to get recaps.")
            case .unavailable(.modelNotReady):
                return .unavailable("Apple Intelligence is still getting ready on this \(DeviceName.model). Try again in a little while.")
            case .unavailable(.deviceNotEligible):
                return .unavailable("Recaps need an \(DeviceName.model) that supports Apple Intelligence.")
            case .unavailable:
                return .unavailable("Apple Intelligence isn't available right now.")
            }
        }
        #endif
        return .unavailable("Recaps need iOS 26 or later with Apple Intelligence.")
    }

    /// Whether to show the button at all: hidden on phones that can never run it.
    static var isSupportedDevice: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .unavailable(.deviceNotEligible) = SystemLanguageModel.default.availability { return false }
            return true
        }
        #endif
        return false
    }
}

// MARK: - The model calls

/// One question to the model: instructions and a prompt in, its reply out. Throws
/// `RecapFailure` (or `CancellationError`). Tests swap in a stand-in.
typealias RecapGenerator = @Sendable (_ instructions: String, _ prompt: String) async throws -> String

/// A chapter's recap, and what it was made from.
struct ChapterRecap: Equatable {
    let summary: String
    /// A passage the model wouldn't recap was left out.
    let hasGaps: Bool
    /// The cache names of the chapter's pieces, to drop pieces that no longer apply.
    let pieceKeys: [String]
}

/// Turns a chapter's text into a recap, a piece at a time.
enum Recapper {
    // Saying whose text it is and that it's fiction keeps the model from treating a violent
    // or foul-mouthed scene as something the reader is asking it to produce.
    /// The examples are made up, not from any book. Each shows one misreading to avoid: a
    /// comparison taken as fact, a plan that was overruled told as done, and words given to
    /// the wrong person. They fixed those misreadings where they were measured, but did no
    /// better than the plain instructions on chapters they were not written against.
    static let recapInstructions = """
    You are a reading companion in a book app for adults. The reader gives you a passage \
    from a published novel they have already read, so they can keep track of the story. \
    Novels can contain violence, strong language and other mature themes; report what \
    happens plainly without repeating graphic detail. Summarize only what happens in the \
    passage: who does what, and why it matters. Never guess or hint at what happens later. \
    You may first be given background: who the narrator is, who some of the people are, \
    and what happened just before. Use it only to call people by the right names. Never \
    repeat it, and never report anything that is not in the passage itself. Write two or \
    three short sentences of plain prose in the past tense, with no heading, list or preamble.

    Three examples of doing it right:
    Passage: The clerk's room smelled of chalk. "Feels like detention," Mara joked. The clerk stamped her permit.
    Recap: Mara joked that the clerk's room felt like detention, and the clerk stamped her permit.
    Passage: "We leave tonight," Tom said. Ana shook her head. "No. We wait for the others." Tom sat back down.
    Recap: Tom wanted to leave that night, but Ana refused and they stayed to wait for the others.
    Passage: Pip sat on Lena's shoulder. "Jon told the guards about us," Pip said. Lena swore.
    Recap: Pip, sitting on Lena's shoulder, told her that Jon had told the guards about them.
    """

    static let describeInstructions = """
    You are a reading companion in a book app for adults. You are given a name and parts \
    of a published novel that mention it. Say in one short line each what the name refers \
    to, as a cast list would. Reply with exactly these two lines and nothing else:
    Kind: what sort of person or creature they are, in one to four words
    Role: their job, rank or standing, in one to four words
    Use only what the excerpts say outright, and do not say what happens. Write Unknown \
    after a label the excerpts don't make clear.
    """

    /// The chapter's recap is made of sentences from its parts' recaps as they stand. Asked
    /// to rewrite them into one, the model changed what they said ("said he was going
    /// down the stairs" came back as "went down the stairs"); asked only which to keep,
    /// it has nothing to change.
    static let combineInstructions = """
    You are a reading companion in a book app for adults. You are given the numbered \
    sentences of a summary of one chapter of a published novel, in order. Merge them into \
    a shorter recap by choosing which sentences to keep: the five that matter most to the \
    story, with how the chapter ends among them. Reply with only the numbers of those \
    sentences, separated by commas, and nothing else.
    """

    private static let answerInstructions = """
    You answer a reader's question about a novel using only the notes and passage provided, \
    which cover just the pages they have read so far. If the answer isn't in them, say you \
    can't tell from what they've read yet. Never speculate about later events. Answer in at \
    most four sentences of plain prose.
    """

    /// A recap of one chapter's text (or the part read so far). Pieces already recapped are
    /// passed in as `known` and each new one is handed to `onPiece` as soon as it's made, so
    /// stopping part-way loses nothing. A piece the model won't take is split and tried in
    /// halves; what still can't be recapped is left out and reported as a gap.
    static func recap(
        _ text: String,
        chapterTitle: String,
        bookTitle: String,
        context: StoryContext? = nil,
        known: [String: RecapCache.Piece] = [:],
        generate: RecapGenerator = Recapper.patient(),
        onPiece: @Sendable (String, RecapCache.Piece) async -> Void = { _, _ in }
    ) async throws -> ChapterRecap {
        let header = "From \(bookTitle), \(chapterTitle):"
        var summaries: [String] = []
        var keys: [String] = []
        var hasGaps = false
        for (index, piece) in RecapText.chunks(text).enumerated() {
            try Task.checkCancellation()
            let key = RecapText.pieceKey(index, piece, informed: context != nil)
            keys.append(key)
            let result: RecapCache.Piece
            if let saved = known[key] {
                result = saved
            } else {
                result = try await summarize(piece, header: header, context: context, opening: index == 0, generate: generate)
                await onPiece(key, result)
            }
            if let summary = result.summary { summaries.append(summary) }
            if result.summary == nil || result.hasGaps == true { hasGaps = true }
        }
        guard !summaries.isEmpty else { throw RecapFailure.declined }
        let summary = try await condense(summaries, generate: generate)
        return ChapterRecap(summary: summary, hasGaps: hasGaps, pieceKeys: keys)
    }

    /// What the model is sent for one passage: the background first when there is any, so
    /// the passage itself is the last thing it reads. `opening` is the chapter's first
    /// passage, the only one told how the chapter before went.
    static func prompt(_ piece: String, header: String, context: StoryContext?, opening: Bool = true) -> String {
        let background = context?.background(for: piece, opening: opening) ?? ""
        guard !background.isEmpty else { return "\(header)\n\n\(piece)" }
        return """
        \(header)

        Background (do not retell it):
        \(background)

        The passage to recap:
        \(piece)
        """
    }

    /// One piece's recap; no summary when the model won't recap it even in smaller pieces.
    private static func summarize(_ piece: String, header: String, context: StoryContext?, opening: Bool, generate: RecapGenerator) async throws -> RecapCache.Piece {
        try Task.checkCancellation()
        do {
            let reply = try await generate(recapInstructions, prompt(piece, header: header, context: context, opening: opening))
            if RecapText.looksLikeRefusal(reply) { throw RecapFailure.declined }
            var summary = RecapText.finished(reply)
            if opening, let context { summary = context.withoutRetelling(summary, passage: piece) }
            return RecapCache.Piece(summary: summary)
        } catch let failure as RecapFailure where failure == .declined || failure == .tooLong || failure == .unknown {
            // Usually one scene trips the model, or the piece is too many tokens: halves
            // get most of the piece recapped either way.
            var parts: [String] = []
            var hasGaps = false
            for half in RecapText.halves(piece) {
                let result = try await summarize(half, header: header, context: context, opening: opening, generate: generate)
                if let summary = result.summary { parts.append(summary) }
                if result.summary == nil || result.hasGaps == true { hasGaps = true }
            }
            guard !parts.isEmpty else { return RecapCache.Piece(summary: nil) }
            return RecapCache.Piece(summary: parts.joined(separator: " "), hasGaps: hasGaps ? true : nil)
        }
    }

    /// The chapter's recap from its pieces' recaps: all of them when they are short
    /// together, else the sentences the model picks out (in groups, in case there are many).
    private static func condense(_ parts: [String], generate: RecapGenerator) async throws -> String {
        let whole = parts.joined(separator: " ")
        guard whole.count > RecapText.shortRecap else { return whole }
        let groups = RecapText.groups(parts)
        var kept: [String] = []
        for group in groups {
            try Task.checkCancellation()
            kept.append(try await choose(group, keeping: max(2, RecapText.keptSentences / groups.count), generate: generate))
        }
        let recap = kept.joined(separator: " ")
        // Many groups, or sentences that run long: an outline of the parts reads better.
        guard recap.count > RecapText.recapLimit, parts.count > 1 else { return recap }
        return StoryDigest.outline(parts, budget: RecapText.recapLimit)
    }

    /// The sentences of these parts worth keeping, as the model picks them by number. When
    /// it won't say (twice), or names too few or too many, they are taken evenly instead.
    private static func choose(_ group: [String], keeping: Int, generate: RecapGenerator) async throws -> String {
        let parts = group.map { RecapText.sentences($0) }
        let sentences = parts.flatMap { $0 }
        guard sentences.count > keeping else { return sentences.joined(separator: " ") }
        let prompt = sentences.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        let instructions = keeping == RecapText.keptSentences
            ? combineInstructions
            : combineInstructions.replacingOccurrences(of: "the five that", with: "the \(RecapText.numberWord(keeping)) that")
        for _ in 0 ..< 2 {
            try Task.checkCancellation()
            do {
                let reply = try await generate(instructions, prompt)
                if var chosen = RecapText.chosen(reply, of: sentences.count, keeping: keeping) {
                    // How it ends is kept whether or not the model thought to.
                    if chosen.last != sentences.count - 1 { chosen.append(sentences.count - 1) }
                    return chosen.map { sentences[$0] }.joined(separator: " ")
                }
            } catch let failure as RecapFailure where failure == .declined || failure == .tooLong || failure == .unknown {
                continue
            }
        }
        return RecapText.spread(parts, keeping: keeping).joined(separator: " ")
    }

    /// What the model says a name is, from parts of the book that mention it, as short
    /// separate claims (`StoryNames.claims`). Empty when it doesn't say (or won't). One
    /// answer is never taken on trust: see `StoryNames.settled`.
    static func describe(
        _ name: String,
        excerpt: String,
        bookTitle: String,
        narrator: String?,
        generate: RecapGenerator
    ) async throws -> [String] {
        guard !excerpt.isEmpty else { return [] }
        let teller = narrator.map { "\nThe narrator, who says \"I\", is \($0)." } ?? ""
        let prompt = "From \(bookTitle).\nName: \(name)\(teller)\n\nExcerpts:\n\(excerpt)"
        do {
            let reply = try await generate(describeInstructions, prompt)
            // It is told the narrator's name and still writes "the narrator" now and then.
            return StoryNames.claims(from: reply, name: name, narrator: narrator)
        } catch let failure as RecapFailure where failure == .declined || failure == .tooLong || failure == .unknown {
            return []
        }
    }

    /// An answer from what is known of the story so far plus the most recent pages.
    /// `notes` is the story in outline, the latest recaps, the chapters that mention the
    /// names asked about and who they are (`RecapWorker.notes`).
    static func answer(
        _ question: String,
        notes: String,
        recentText: String,
        bookTitle: String,
        generate: RecapGenerator = Recapper.patient()
    ) async throws -> String {
        let prompt = """
        Book: \(bookTitle)

        Notes on what the reader has read so far:
        \(notes)

        The most recent pages:
        \(RecapText.tail(recentText, characters: 3_000))

        Question: \(question)
        """
        return try await generate(answerInstructions, prompt)
    }

    /// Wraps a generator so a busy model (rate limited, timed out, still loading) is given
    /// a moment and asked again, instead of failing the chapter.
    static func patient(
        _ generate: @escaping RecapGenerator = Recapper.model,
        waits: [Duration] = [.seconds(2), .seconds(8), .seconds(20)]
    ) -> RecapGenerator {
        { instructions, prompt in
            for wait in waits {
                do {
                    return try await generate(instructions, prompt)
                } catch RecapFailure.busy {
                    try await Task.sleep(for: wait)
                }
            }
            return try await generate(instructions, prompt)
        }
    }

    /// The on-device model, giving the same recap for the same text every time, so two
    /// readers of a book see the same thing (on the same version of iOS).
    static let model = onDevice(varied: false)
    /// The same, with some chance in it: what "Redo" uses, or it would only repeat itself.
    static let varied = onDevice(varied: true)

    /// A new session per call keeps each prompt small.
    private static func onDevice(varied: Bool) -> RecapGenerator {
        { instructions, prompt in
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *) {
                guard case .available = StorySoFar.availability else { throw RecapFailure.unavailable }
                // Recapping a novel is rewriting text the reader supplied, which is what this
                // setting is for: the default safety filter rejects fight scenes and swearing
                // outright. The model may still decline in words; see `looksLikeRefusal`.
                let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
                let session = LanguageModelSession(model: model, instructions: instructions)
                do {
                    let options = varied
                        ? GenerationOptions(temperature: 0.8, maximumResponseTokens: 400)
                        : GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 400)
                    let response = try await session.respond(to: prompt, options: options)
                    return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                } catch is CancellationError {
                    throw CancellationError()
                } catch let error as LanguageModelSession.GenerationError {
                    throw RecapFailure(error)
                } catch {
                    if #available(iOS 27.0, *) {
                        if let error = error as? LanguageModelError { throw RecapFailure(error) }
                        // A second request on a session, or the model's files not being ready.
                        if error is LanguageModelSession.Error || error is SystemLanguageModel.Error { throw RecapFailure.busy }
                    }
                    throw RecapFailure.classify(error)
                }
            }
            #endif
            throw RecapFailure.unavailable
        }
    }
}

// MARK: - State for the sheet

/// The question box. The recaps themselves live in the book's `RecapWorker`.
@MainActor
@Observable
final class StorySoFarModel {
    private(set) var answer: String?
    private(set) var answering = false
    var question = ""

    let availability = StorySoFar.availability

    func ask(_ worker: RecapWorker) async {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let source = worker.source, !q.isEmpty, !answering else { return }
        answering = true
        answer = nil
        defer { answering = false }
        let notes = worker.notes(for: q)
        let recent = source.chapters.last.map(\.text) ?? ""
        do {
            answer = try await Recapper.answer(q, notes: notes, recentText: recent, bookTitle: source.bookTitle)
        } catch {
            answer = (error as? RecapFailure).map(\.message) ?? "Couldn't answer that right now."
        }
    }
}

// MARK: - Sheet

/// "The Story So Far": a recap per chapter read, newest first, and a box to ask about it.
/// Recaps made ahead of time show at once; the rest fill in while the sheet is open, and
/// carry on after it closes.
struct StorySoFarSheet: View {
    let source: @MainActor () async -> StorySource?
    let worker: RecapWorker
    @State private var model = StorySoFarModel()
    @State private var loaded = false
    @State private var namingNarrator = false
    @State private var narratorDraft = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label(worker.limitLabel.isEmpty ? "Only from pages you've read" : worker.limitLabel, systemImage: "lock.shield")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.inkMuted)

                    if case .unavailable(let why) = model.availability {
                        EmptyNote("Recaps aren't available", detail: why)
                    } else {
                        askBox
                        status
                        narratorRow
                    }

                    if loaded && worker.cards.isEmpty {
                        EmptyNote("Nothing to recap yet", detail: "Read a little further and come back.")
                    }
                    ForEach(worker.cards.reversed()) { card in
                        cardView(card)
                    }

                    Text("Made on this \(DeviceName.model) by Apple Intelligence from the pages you've read. It can be wrong.")
                        .font(.caption)
                        .foregroundStyle(Theme.inkFaint)
                }
                .padding(20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .ambientBackground()
            .navigationTitle("The Story So Far")
            .usageScreen("Story so far")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                guard !loaded else { return }
                if let src = await source() { worker.refresh(src, eager: true) }
                loaded = true
            }
            .onDisappear { worker.sheetClosed() }
            .alert("Who tells the story?", isPresented: $namingNarrator) {
                TextField("Name", text: $narratorDraft)
                    .textInputAutocapitalization(.words)
                Button("Save") { worker.setNarrator(narratorDraft) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Recaps call the narrator by this name. Leave it empty if no one person tells the story.")
            }
        }
    }

    /// Who the recaps take "I" to be, for a book told in the first person, with a way to
    /// put it right.
    @ViewBuilder private var narratorRow: some View {
        if worker.narrator != nil || worker.firstPerson {
            HStack(spacing: 10) {
                Label(worker.narrator.map { "Told by \($0)" } ?? "Told by an unnamed narrator", systemImage: "person.wave.2")
                    .font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
                Spacer(minLength: 0)
                Button(worker.narrator == nil ? "Set name" : "Change") {
                    narratorDraft = worker.narrator ?? ""
                    namingNarrator = true
                }
                .buttonStyle(.smallPill)
            }
        }
    }

    /// What's being worked on, or why nothing is.
    @ViewBuilder private var status: some View {
        if let working = worker.workingTitle {
            HStack(spacing: 8) {
                ProgressView()
                Text(worker.remaining > 1 ? "Recapping \(working) · \(worker.remaining) to go" : "Recapping \(working)…")
                    .font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
        } else if let note = worker.note {
            HStack(spacing: 8) {
                ProgressView()
                Text(note).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
        } else if let stalled = worker.stalled, worker.remaining > 0 {
            HStack(spacing: 10) {
                Text(stalled.message).font(.footnote).foregroundStyle(Theme.inkMuted)
                Spacer(minLength: 0)
                Button("Try again") { worker.resume() }.buttonStyle(.smallPill)
            }
        }
    }

    private func cardView(_ card: RecapWorker.Card) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.complete ? card.title : "\(card.title) · so far")
                    .font(Theme.display(17))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                if card.summary != nil, card.state == .ready {
                    Button {
                        worker.redo(card.index)
                    } label: {
                        Image(systemName: "arrow.clockwise").font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(Theme.inkFaint)
                    .accessibilityLabel("Redo this recap")
                }
            }
            if let summary = card.summary {
                Text(summary).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.85))
                if card.hasGaps {
                    Text("Apple Intelligence left part of this chapter out.").font(.footnote).foregroundStyle(Theme.inkFaint)
                }
            }
            switch card.state {
            case .ready:
                EmptyView()
            case .updating:
                Text("Updating…").font(.footnote).foregroundStyle(Theme.inkFaint)
            case .working:
                Text("Recapping…").font(.footnote).foregroundStyle(Theme.inkFaint)
            case .waiting:
                Text("Waiting…").font(.footnote).foregroundStyle(Theme.inkFaint)
            case .failed(let why):
                HStack(spacing: 10) {
                    Text(why.message).font(.footnote).foregroundStyle(Theme.inkFaint)
                    Spacer(minLength: 0)
                    Button("Try again") { worker.redo(card.index) }.buttonStyle(.smallPill)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(cornerRadius: 18, padding: 16)
    }

    private var askBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                TextField("Ask about the story so far", text: $model.question)
                    .submitLabel(.send)
                    .onSubmit { Task { await model.ask(worker) } }
                if model.answering {
                    ProgressView()
                } else if !model.question.isEmpty {
                    Button("Ask") { Task { await model.ask(worker) } }.buttonStyle(.smallPill(selected: true))
                }
            }
            .glassField()
            if let answer = model.answer {
                Text(answer).font(.subheadline).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel(cornerRadius: 18, padding: 14)
            }
        }
    }
}
