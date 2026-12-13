import XCTest
@testable import Aurora

/// A stand-in for the on-device model: records what it was asked and answers by rule.
private final class Script: @unchecked Sendable {
    typealias Reply = @Sendable (_ instructions: String, _ prompt: String) throws -> String

    private let lock = NSLock()
    private var asked: [(instructions: String, prompt: String)] = []
    private var reply: Reply

    init(_ reply: @escaping Reply = { _, prompt in "Recap of \(prompt.count)." }) {
        self.reply = reply
    }

    func answer(with reply: @escaping Reply) {
        lock.withLock { self.reply = reply }
    }

    var generate: RecapGenerator {
        { instructions, prompt in
            let reply = self.lock.withLock { () -> Reply in
                self.asked.append((instructions, prompt))
                return self.reply
            }
            return try reply(instructions, prompt)
        }
    }

    var calls: [(instructions: String, prompt: String)] { lock.withLock { asked } }
    /// Prompts that recap a piece of text (not merges, digests or questions about names).
    var recapPrompts: [String] { prompts(.recap) }
    var mergeCount: Int { prompts(.merge).count }
    func prompts(_ kind: Kind) -> [String] { calls.filter { Script.kind($0.instructions) == kind }.map { $0.prompt } }

    /// What the model is being asked to do, told from its instructions.
    enum Kind { case recap, merge, describe, narrator, other }

    static func kind(_ instructions: String) -> Kind {
        if instructions.contains("Summarize only what happens") { return .recap }
        if instructions.contains("Merge them") { return .merge }
        if instructions.contains("Say in one short line") { return .describe }
        if instructions.contains("belongs to the narrator") { return .narrator }
        return .other
    }

    static func isMerge(_ instructions: String) -> Bool { kind(instructions) == .merge }

    /// Answers by what is asked: a recap per chapter ("Chapter 2 happened."), and fixed
    /// replies for the rest.
    static func story(describe: String = "Unknown", narrator: String = "None") -> Script {
        Script { instructions, prompt in
            switch kind(instructions) {
            case .recap: return "\(chapter(of: prompt)) happened."
            case .merge: return "Merged."
            case .describe: return describe
            case .narrator: return narrator
            case .other: return "Answer."
            }
        }
    }

    /// "Chapter 2" from a recap prompt's first line, "From The Book, Chapter 2:".
    static func chapter(of prompt: String) -> String {
        let first = prompt.prefix(while: { $0 != "\n" })
        return String(first.dropFirst("From The Book, ".count).dropLast())
    }
}

/// Pieces handed back as they are made.
private final class PieceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var saved: [String: RecapCache.Piece] = [:]
    func put(_ key: String, _ piece: RecapCache.Piece) { lock.withLock { saved[key] = piece } }
    var pieces: [String: RecapCache.Piece] { lock.withLock { saved } }
}

/// A story told as "I" by someone the others call Carl, about 230 characters a round.
private func firstPersonStory(rounds: Int) -> String {
    var text = ""
    for n in 1 ... rounds {
        text += "I ran down corridor \(n) with my axe and I kept my head low. "
        text += "\u{201C}Get down, Carl!\u{201D} Donut said, and I dropped to my knees.\n"
        text += "\u{201C}Carl, look at this,\u{201D} Donut said. I looked at it for myself.\n"
        text += "\u{201C}Come on, Donut,\u{201D} I said to her. Donut ran ahead of me.\n"
    }
    return text
}

/// Counts calls from inside a `Script`'s reply.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    /// The number of this call, from 1.
    func next() -> Int { lock.withLock { count += 1; return count } }
}

/// A chapter in which Mordecai matters (named five times, acting in three) and the book
/// says who he is.
private func mordecaiChapter() -> String {
    prose(500) + "\nWe met Mordecai, the guide, at the gate.\nMordecai waved and Mordecai laughed.\n"
        + "Then Mordecai left with us.\nLater Mordecai sang to the guards.\n" + prose(300)
}

/// A chapter that names Mordecai `times` more, one paragraph each, after `opening`.
private func moreOfMordecai(_ times: Int, opening: String = "") -> String {
    prose(300) + "\n" + opening + (1 ... times).map { "On day \($0) Mordecai walked the wall.\n" }.joined() + prose(300)
}

/// About `characters` of plain sentences, each one different.
private func prose(_ characters: Int, about word: String = "harbour") -> String {
    var text = ""
    var n = 0
    while text.count < characters {
        n += 1
        text += "Sentence \(n) about the \(word) carried on a little further. "
    }
    return text
}

final class RecapTextTests: XCTestCase {
    func testFailuresAreSortedByCaseNameOnBothSystemVersions() {
        // iOS 26: LanguageModelSession.GenerationError
        XCTAssertEqual(RecapFailure.named("guardrailViolation(Context(debugDescription: \"rate limited words\"))"), .declined)
        XCTAssertEqual(RecapFailure.named("FoundationModels.LanguageModelSession.GenerationError.refusal(x, y)"), .declined)
        XCTAssertEqual(RecapFailure.named("exceededContextWindowSize(Context())"), .tooLong)
        XCTAssertEqual(RecapFailure.named("rateLimited(Context())"), .busy)
        XCTAssertEqual(RecapFailure.named("concurrentRequests(Context())"), .busy)
        XCTAssertEqual(RecapFailure.named("assetsUnavailable(Context())"), .busy)
        XCTAssertEqual(RecapFailure.named("unsupportedLanguageOrLocale(Context())"), .language)
        // iOS 27: LanguageModelError
        XCTAssertEqual(RecapFailure.named("FoundationModels.LanguageModelError.contextSizeExceeded(x)"), .tooLong)
        XCTAssertEqual(RecapFailure.named("timeout(Timeout())"), .busy)
        XCTAssertEqual(RecapFailure.named("somethingNew(Context(debugDescription: \"guardrail\"))"), .unknown)
        // What the iOS 27 error really prints (it has no case name in it).
        XCTAssertEqual(RecapFailure.named("May contain unsafe content"), .declined)
        XCTAssertEqual(RecapFailure.named("Response may contain sensitive or unsafe content"), .declined)
        XCTAssertEqual(RecapFailure.named("Content contains 11451 tokens, which exceeds the maximum allowed context size of 8192."), .tooLong)
        XCTAssertEqual(RecapFailure.classify(RecapFailure.busy), .busy)
    }

    func testSpotsAnApologyInPlaceOfARecap() {
        XCTAssertTrue(RecapText.looksLikeRefusal("I'm sorry, but I can't assist with that request."))
        XCTAssertTrue(RecapText.looksLikeRefusal("I\u{2019}m sorry, I cannot help with that."))
        XCTAssertTrue(RecapText.looksLikeRefusal("I apologize, but I cannot fulfill this request."))
        XCTAssertTrue(RecapText.looksLikeRefusal("The passage contains unsafe content."))
        XCTAssertTrue(RecapText.looksLikeRefusal(""))
        XCTAssertFalse(RecapText.looksLikeRefusal("Carl apologized to Donut and they fought the boss. He could not save the crawlers on the stairs."))
        XCTAssertFalse(RecapText.looksLikeRefusal("Sorry was the last word Mara said before the door shut, and Idris could not help her."
            + String(repeating: " The search went on through the night.", count: 8)))
    }

    func testAPartReadChapterSharesItsEarlierPiecesWithTheWholeChapter() {
        let whole = prose(15_000)
        let partRead = String(whole.prefix(9_000))
        let all = RecapText.chunks(whole)
        let some = RecapText.chunks(partRead)
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(some.count, 2)
        XCTAssertEqual(some[0], all[0])
        XCTAssertEqual(RecapText.pieceKey(0, some[0]), RecapText.pieceKey(0, all[0]))
        // The part-read chapter's last piece stops short, so it gets its own name.
        XCTAssertNotEqual(RecapText.pieceKey(1, some[1]), RecapText.pieceKey(1, all[1]))
    }

    func testHalvesAndMergeGroups() {
        let piece = prose(5_600)
        let halves = RecapText.halves(piece)
        XCTAssertGreaterThan(halves.count, 1)
        XCTAssertEqual(halves.joined(separator: " ").count, piece.trimmingCharacters(in: .whitespaces).count)
        XCTAssertTrue(halves.allSatisfy { $0.count <= 3_100 })
        XCTAssertEqual(RecapText.halves(prose(1_500)), [])

        let parts = Array(repeating: String(repeating: "a", count: 2_000), count: 5)
        XCTAssertEqual(RecapText.groups(parts, budget: 5_000).map(\.count), [2, 2, 1])
        XCTAssertEqual(RecapText.groups(Array(repeating: "short", count: 10)).map(\.count), [8, 2])
    }

    func testAReplyCutOffMidSentenceEndsAtItsLastWholeOne() {
        XCTAssertEqual(RecapText.finished("The first part went well. The second part went badly. And then the"),
                       "The first part went well. The second part went badly.")
        XCTAssertEqual(RecapText.finished("Para one.\n\nPara two."), "Para one. Para two.")
        XCTAssertEqual(RecapText.finished("One long sentence that the model never got to the end of"),
                       "One long sentence that the model never got to the end of")
        XCTAssertEqual(RecapText.sentences("Mr. Smith left. He ran! \u{201C}Why?\u{201D} Done"),
                       ["Mr. Smith left.", "He ran!", "\u{201C}Why?\u{201D}", "Done"])
        XCTAssertEqual(RecapText.lead("Short one. Second."), "Short one.")
        let long = String(repeating: "word ", count: 30) + "here, " + String(repeating: "more ", count: 30) + "end."
        XCTAssertTrue(RecapText.lead(long).hasSuffix("word here."))
        XCTAssertLessThan(RecapText.lead(long).count, 200)
    }

    func testTheStoryInOutlineIsTheOpeningSentenceOfEachRecap() {
        XCTAssertEqual(StoryDigest.outline(["One. More.", "Two. More."], budget: 400), "One. Two.")
        // Too many for the room: every few, counted back from the newest.
        let recaps = (1 ... 10).map { "Chapter \($0) happened. Detail." }
        XCTAssertEqual(StoryDigest.outline(recaps, budget: 60), "Chapter 2 happened. Chapter 6 happened. Chapter 10 happened.")
        XCTAssertEqual(StoryDigest.outline([], budget: 60), "")
    }

    func testOldCacheFilesAndUnknownReasonsStillLoad() throws {
        let old = #"{"chapters":{"3":{"title":"Three","summary":"It rained.","length":900}}}"#
        let cache = try JSONDecoder().decode(RecapCache.self, from: Data(old.utf8))
        XCTAssertEqual(cache.chapters[3]?.summary, "It rained.")
        XCTAssertNil(cache.pieces)

        let newer = #"{"chapters":{},"failures":{"2":{"length":10,"attempts":1,"reason":"someFutureReason"}}}"#
        XCTAssertEqual(try JSONDecoder().decode(RecapCache.self, from: Data(newer.utf8)).failures?[2]?.reason, .unknown)

        var full = RecapCache()
        full.pieces = [1: ["0:10": .init(summary: "A"), "1:4": .init(summary: nil)]]
        full.failures = [1: .init(length: 14, attempts: 2, reason: .declined)]
        let back = try JSONDecoder().decode(RecapCache.self, from: JSONEncoder().encode(full))
        XCTAssertEqual(back.pieces?[1]?["0:10"]?.summary, "A")
        XCTAssertEqual(back.pieces?[1]?["1:4"], .init(summary: nil))
        XCTAssertEqual(back.failures?[1], full.failures?[1])
    }
}

final class RecapperTests: XCTestCase {
    func testTheRecapInstructionsCarryWorkedExamplesAndLeaveRoomForThePassage() {
        let instructions = Recapper.recapInstructions
        XCTAssertTrue(instructions.contains("Summarize only what happens"))
        XCTAssertEqual(instructions.components(separatedBy: "\nPassage: ").count - 1, 3)
        XCTAssertEqual(instructions.components(separatedBy: "\nRecap: ").count - 1, 3)
        // A comparison stays a comparison, an overruled plan is not told as done, and the
        // words stay with whoever said them.
        XCTAssertTrue(instructions.contains("joked that the clerk's room felt like detention"))
        XCTAssertTrue(instructions.contains("Tom wanted to leave that night, but Ana refused"))
        XCTAssertTrue(instructions.contains("Pip, sitting on Lena's shoulder, told her"))
        // The phone's model reads 4,096 tokens in all. A full piece measured up to about
        // 1,600 and the reply may take 400; these instructions measured 321 at about 1,350
        // characters, so 2,000 characters keeps them well under a quarter of the window.
        XCTAssertLessThanOrEqual(instructions.count, 2_000)
        XCTAssertLessThanOrEqual(RecapText.chunkCharacters, 6_000)
    }

    private func makeRecap(_ text: String, known: [String: RecapCache.Piece] = [:], _ script: Script, box: PieceBox = PieceBox()) async throws -> ChapterRecap {
        try await Recapper.recap(text, chapterTitle: "Chapter 4", bookTitle: "The Book", known: known, generate: script.generate) { key, piece in
            box.put(key, piece)
        }
    }

    func testAPassageTheModelDeclinesIsLeftOutAndTheRestIsRecapped() async throws {
        // One piece (under 6,000 characters) with one scene the model won't touch.
        let text = "The GORE scene opened the chapter. " + prose(5_400)
        let script = Script { _, prompt in
            if prompt.contains("GORE") { throw RecapFailure.declined }
            return "Recap of \(prompt.count)."
        }
        let recap = try await makeRecap(text, script)

        XCTAssertTrue(recap.hasGaps)
        XCTAssertFalse(recap.summary.isEmpty)
        let declined = script.recapPrompts.filter { $0.contains("GORE") }
        let accepted = script.recapPrompts.filter { !$0.contains("GORE") }
        // The whole piece, then its first half, then that half's first half.
        XCTAssertEqual(declined.count, 3)
        // Everything outside the smallest piece around the scene was recapped.
        XCTAssertGreaterThan(accepted.map(\.count).reduce(0, +), 3_400)
    }

    func testAnApologyCountsAsDeclining() async throws {
        let text = "The GORE scene opened the chapter. " + prose(5_400)
        let script = Script { _, prompt in
            prompt.contains("GORE") ? "I'm sorry, but I can't assist with that." : "Recap of \(prompt.count)."
        }
        let recap = try await makeRecap(text, script)
        XCTAssertTrue(recap.hasGaps)
        XCTAssertFalse(recap.summary.contains("sorry"))
    }

    func testTextTooLongForTheModelIsSplitInsteadOfFailing() async throws {
        let script = Script { _, prompt in
            if prompt.count > 3_500 { throw RecapFailure.tooLong }
            return "Recap of \(prompt.count)."
        }
        let recap = try await makeRecap(prose(5_600), script)
        XCTAssertFalse(recap.hasGaps)
        XCTAssertGreaterThanOrEqual(script.recapPrompts.filter { $0.count <= 3_500 }.count, 2)
    }

    func testAChapterTheModelDeclinesEntirelyFails() async {
        let script = Script { _, _ in throw RecapFailure.declined }
        do {
            _ = try await makeRecap(prose(2_000), script)
            XCTFail("Expected the recap to fail")
        } catch {
            XCTAssertEqual(error as? RecapFailure, .declined)
        }
    }

    func testABusyModelIsNotMistakenForADeclinedChapter() async {
        let script = Script { _, _ in throw RecapFailure.busy }
        do {
            _ = try await makeRecap(prose(7_000), script)
            XCTFail("Expected the recap to stop")
        } catch {
            XCTAssertEqual(error as? RecapFailure, .busy)
        }
        // It stopped at once instead of chopping the text up.
        XCTAssertEqual(script.calls.count, 1)
    }

    func testPiecesAlreadyMadeAreNotMadeAgain() async throws {
        let text = prose(15_000)
        let script = Script()
        let box = PieceBox()
        let first = try await makeRecap(text, script, box: box)
        XCTAssertEqual(script.recapPrompts.count, 3)
        XCTAssertEqual(Set(box.pieces.keys), Set(first.pieceKeys))

        let again = try await makeRecap(text, known: box.pieces, script)
        XCTAssertEqual(script.recapPrompts.count, 3, "no piece was recapped twice")
        XCTAssertEqual(script.mergeCount, 0, "pieces this short are the recap as they stand")
        XCTAssertEqual(again.summary, first.summary)
        XCTAssertEqual(again.pieceKeys, first.pieceKeys)
    }

    func testReadingFurtherOnlyRecapsTheNewPages() async throws {
        let whole = prose(15_000)
        let script = Script()
        let box = PieceBox()
        _ = try await makeRecap(String(whole.prefix(9_000)), script, box: box)
        XCTAssertEqual(script.recapPrompts.count, 2)

        _ = try await makeRecap(whole, known: box.pieces, script, box: box)
        // The first piece is reused; the grown second piece and the new third are made.
        XCTAssertEqual(script.recapPrompts.count, 4)
    }

    /// A piece's recap of four sentences, each naming the piece (by its length) and its place.
    private static func fourSentences(_ prompt: String) -> String {
        (1 ... 4).map { "Part \(prompt.count) sentence \($0) says what happened there at some length." }.joined(separator: " ")
    }

    func testTheChaptersRecapIsSentencesOfItsPiecesChosenByNumber() async throws {
        let script = Script { instructions, prompt in
            if Script.isMerge(instructions) { return "2, 5, 7, 9, 10" }
            return Self.fourSentences(prompt)
        }
        let box = PieceBox()
        let recap = try await makeRecap(prose(15_000), script, box: box)
        let sentences = recap.pieceKeys.compactMap { box.pieces[$0]?.summary }.flatMap { RecapText.sentences($0) }
        XCTAssertEqual(sentences.count, 12)
        XCTAssertEqual(script.mergeCount, 1)
        // It is shown every sentence with its number and nothing else.
        XCTAssertEqual(script.prompts(.merge)[0], sentences.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        // What it picked, word for word, and how the chapter ends though it didn't pick that.
        XCTAssertEqual(recap.summary, [1, 4, 6, 8, 9, 11].map { sentences[$0] }.joined(separator: " "))
    }

    func testAChoiceThatIsNotNumbersGivesWayToSentencesTakenEvenly() async throws {
        for reply in ["Carl went down the stairs.", "1, 2, 40", "1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12", "3"] {
            let script = Script { instructions, prompt in
                if Script.isMerge(instructions) { return reply }
                return Self.fourSentences(prompt)
            }
            let box = PieceBox()
            let recap = try await makeRecap(prose(15_000), script, box: box)
            let parts = recap.pieceKeys.compactMap { box.pieces[$0]?.summary }.map { RecapText.sentences($0) }
            XCTAssertEqual(script.mergeCount, 2, "asked twice, then gave up")
            // Each piece's first sentence, then last ones until there are five, the chapter's last among them.
            XCTAssertEqual(recap.summary, [parts[0][0], parts[0][3], parts[1][0], parts[2][0], parts[2][3]].joined(separator: " "), reply)
        }
    }

    func testWhenTheChoiceIsDeclinedSentencesAreTakenEvenly() async throws {
        let script = Script { instructions, prompt in
            if Script.isMerge(instructions) { throw RecapFailure.declined }
            return Self.fourSentences(prompt)
        }
        let box = PieceBox()
        let recap = try await makeRecap(prose(15_000), script, box: box)
        XCTAssertEqual(script.mergeCount, 2, "asked twice, then gave up")
        let every = recap.pieceKeys.compactMap { box.pieces[$0]?.summary }.flatMap { RecapText.sentences($0) }
        let kept = RecapText.sentences(recap.summary)
        XCTAssertEqual(kept.count, 5)
        XCTAssertTrue(kept.allSatisfy(every.contains), "every sentence is one a piece's recap had")
        XCTAssertEqual(kept.last, every.last)
    }

    func testChosenSentencesThatRunTooLongGiveWayToAnOutlineOfThePieces() async throws {
        let script = Script { instructions, prompt in
            if Script.isMerge(instructions) { return "1, 2, 3, 4, 5" }
            return "Opening of part \(prompt.count). " + (1 ... 4).map { "Sentence \($0) " + String(repeating: "goes on and on ", count: 20) + "to its end." }.joined(separator: " ")
        }
        let box = PieceBox()
        let recap = try await makeRecap(prose(15_000), script, box: box)
        let parts = recap.pieceKeys.compactMap { box.pieces[$0]?.summary }
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(recap.summary, parts.map { RecapText.lead($0) }.joined(separator: " "))
        XCTAssertLessThan(recap.summary.count, RecapText.recapLimit)
    }

    func testTheModelsChoiceIsReadFromItsReply() {
        XCTAssertEqual(RecapText.chosen("2, 4, 5, 12, 15", of: 15, keeping: 5), [1, 3, 4, 11, 14])
        XCTAssertEqual(RecapText.chosen("Sentences 8,9 and 3.\n10, 3", of: 12, keeping: 5), [2, 7, 8, 9])
        XCTAssertNil(RecapText.chosen("The most important are the first five.", of: 12, keeping: 5))
        XCTAssertNil(RecapText.chosen("0, 1, 2, 3", of: 12, keeping: 5), "there is no sentence 0")
        XCTAssertNil(RecapText.chosen("1, 2", of: 12, keeping: 5), "far fewer than asked for")
        XCTAssertNil(RecapText.chosen("1,2,3,4,5,6,7,8", of: 12, keeping: 5), "nearly all of them is no choice")
    }

    func testPatienceAsksABusyModelAgain() async throws {
        let script = Script()
        let tries = PieceBox()
        script.answer { _, _ in
            tries.put("\(tries.pieces.count)", .init(summary: nil))
            if tries.pieces.count < 3 { throw RecapFailure.busy }
            return "Done."
        }
        let patient = Recapper.patient(script.generate, waits: [.zero, .zero, .zero])
        let reply = try await patient("instructions", "prompt")
        XCTAssertEqual(reply, "Done.")
        XCTAssertEqual(script.calls.count, 3)

        let never = Script { _, _ in throw RecapFailure.busy }
        do {
            _ = try await Recapper.patient(never.generate, waits: [.zero, .zero])("i", "p")
            XCTFail("Expected it to give up")
        } catch {
            XCTAssertEqual(error as? RecapFailure, .busy)
        }
        XCTAssertEqual(never.calls.count, 3)
    }
}

final class StoryMemoryTests: XCTestCase {
    func testFindsTheNameOthersCallTheNarrator() {
        let evidence = Narrator.scan(firstPersonStory(rounds: 6))
        XCTAssertTrue(evidence.isFirstPerson)
        // Donut is spoken to as well, but the narration names her all the time.
        XCTAssertEqual(evidence.names.map(\.name), ["Carl", "Donut"])
        XCTAssertEqual(evidence.candidates, ["Carl"])
        XCTAssertEqual(evidence.names.first?.narrated, 0)
        // The counts from 150,000 characters of a real first-person novel.
        let real = Narrator.Evidence(firstPersonShare: 0.04, names: [
            .init(name: "Carl", addressed: 21, spoken: 31, narrated: 16),
            .init(name: "Donut", addressed: 16, spoken: 33, narrated: 181),
            .init(name: "Mongo", addressed: 6, spoken: 9, narrated: 62),
        ])
        XCTAssertEqual(real.candidates, ["Carl"])

        // Told in the third person: nobody to name.
        let third = String(repeating: "Mara ran down the hall. \u{201C}Get down, Idris!\u{201D} Mara said, and Idris dropped.\n", count: 8)
        XCTAssertFalse(Narrator.scan(third).isFirstPerson)
        XCTAssertEqual(Narrator.scan(third).candidates, [])
    }

    func testTheModelHasToAgreeOnTheNarrator() async throws {
        let text = firstPersonStory(rounds: 45)
        let agrees = Script.story(narrator: "The narrator is Carl.")
        let found = try await Narrator.find(in: text, generate: agrees.generate)
        XCTAssertEqual(found, .init(firstPerson: true, narrator: "Carl"))
        XCTAssertGreaterThanOrEqual(agrees.prompts(.narrator).count, 2)

        let unsure = Script.story(narrator: "None")
        let none = try await Narrator.find(in: text, generate: unsure.generate)
        XCTAssertEqual(none, .init(firstPerson: true, narrator: nil))

        // "None" for some passages is no vote; two that name him are enough.
        final class Count: @unchecked Sendable { var asked = 0 }
        let count = Count()
        let partly = Script { _, _ in
            count.asked += 1
            return count.asked <= 2 ? "Carl" : "None"
        }
        let some = try await Narrator.find(in: text, generate: partly.generate)
        XCTAssertEqual(some.narrator, "Carl")

        XCTAssertEqual(Narrator.vote(reply: "carl", options: ["Carl", "Donut"]), "Carl")
        XCTAssertNil(Narrator.vote(reply: "Carl or Donut", options: ["Carl", "Donut"]))
        XCTAssertNil(Narrator.vote(reply: "None", options: ["Carl", "Donut"]))
        XCTAssertEqual(Narrator.decide(["Carl", "Carl", nil]), "Carl")
        XCTAssertNil(Narrator.decide(["Carl", "Donut", nil]))
        XCTAssertNil(Narrator.decide(["Carl", "Carl", nil, nil, nil]))
        XCTAssertNil(Narrator.decide(["Carl"]))
        XCTAssertEqual(Narrator.clean("  Carl \n "), "Carl")
        XCTAssertNil(Narrator.clean("   "))
    }

    func testFindsThePeopleInAChapterWithoutTheModel() {
        let text = "We met Mordecai at the gate and Mordecai waved. Later Mordecai left. The gate was shut. Monday came."
        XCTAssertEqual(StoryNames.find(in: text), ["Mordecai": .init(uses: 3, acts: 2)])

        // A book's capitalised terms aren't people: they only appear inside a longer title.
        let game = "Donut picked the Artist Alley Mogul class. The Artist Alley Mogul class was rare, and Donut smiled."
        XCTAssertEqual(StoryNames.find(in: game), ["Donut": .init(uses: 2, acts: 2)])

        // A speaker named straight after the closing quote still counts.
        let speech = "\u{201C}Stay close,\u{201D} Zev said.\n\u{201C}Why?\u{201D} asked Zev. Nobody else spoke."
        XCTAssertEqual(StoryNames.find(in: speech)["Zev"], .init(uses: 2, acts: 2))
        // People who are talked about or who write, and the things that only look like them.
        let chat = """
        I read the messages again.
        Zev: Hello, hello.
        Zev: Good news, you two.
        I told Zev we would do it. It was Odette\u{2019}s advice, and Odette had said to wait.
        \u{201C}Let\u{2019}s go,\u{201D} I said. \u{201C}Let\u{2019}s move.\u{201D} I thought, Let\u{2019}s not.
        Strength: 20
        Strength: 23
        I had more Strength now, and more Strength than before.
        He nodded. He smiled. I saw that He nodded again, and He laughed.
        """
        let found = StoryNames.find(in: chat)
        XCTAssertEqual(found["Zev"]?.acts, 2)
        XCTAssertEqual(found["Odette"]?.acts, 2)
        XCTAssertNil(found["Let"])
        XCTAssertNil(found["He"])
        XCTAssertEqual(found["Strength"]?.acts ?? 0, 0)
        // A written line is speech, so the name in front of it isn't the narration's.
        let written = Narrator.split("Carl: Good to know, Zev.\nI walked on.")
        XCTAssertEqual(written.speech, ["Good to know, Zev."])
        XCTAssertFalse(written.narration.contains("Carl"))

        XCTAssertEqual(StoryNames.present(in: "Then Mordecai spoke to Zev.", known: ["Mordecai", "Donut"]), ["Mordecai"])
        XCTAssertEqual(StoryNames.mentioned(in: "who is mordecai again?", known: ["Mordecai", "Donut"]), ["Mordecai"])
    }

    func testFindsWhatTheBookSaysAboutAName() {
        let chapter = "Alpha line.\nZev walked in.\nZevon sang.\nNothing here.\nThen Zev left."
        XCTAssertEqual(StoryNames.passages(about: "Zev", in: [chapter]).map(\.text), ["Zev walked in.", "Then Zev left."])
        XCTAssertEqual(StoryNames.passages(about: "Mongo", in: [chapter]), [])

        // Sentences that say who someone is, as against ones where they only do something.
        for (who, stated) in [
            ("Mordecai", "We met Mordecai, the guide, at the gate."), ("Zev", "Zev was a liaison for the show."),
            ("Donut", "I picked up my cat Donut."), ("Mordecai", "\u{201C}You\u{2019}re my manager, Mordecai,\u{201D} Donut said."),
            ("Gordo", "There was a gnome named Gordo."), ("Heather", "Heather the Bear!"), ("Mordecai", "Mordecai \u{2013} Incubus."),
            ("Grimaldi", "Grimaldi was more than just the owner."), ("Donut", "He bowed to Princess Donut and left."),
        ] {
            XCTAssertTrue(StoryNames.saysWho(who, in: stated), stated)
        }
        for (who, plain) in [
            ("Mordecai", "Mordecai waved at us."), ("Donut", "I kept my eyes on Donut."), ("Donut", "Then Donut ran."),
            ("Zev", "\u{201C}Run, Zev!\u{201D} I said."),
        ] {
            XCTAssertFalse(StoryNames.saysWho(who, in: plain), plain)
        }

        // What says who they are comes first and goes to both readings; the rest is dealt out.
        let book = ["Mordecai waved.\nMordecai sat down.\nNobody spoke.", "We met Mordecai, the guide, at the gate.\nMordecai left.\nMordecai sang."]
        XCTAssertEqual(StoryNames.passages(about: "Mordecai", in: book).map(\.rank), [1, 1, 0, 1, 1])
        let readings = StoryNames.readings(about: "Mordecai", in: book)
        XCTAssertEqual(readings?.first, "Mordecai waved.\nWe met Mordecai, the guide, at the gate.\nMordecai left.")
        XCTAssertEqual(readings?.second, "Mordecai sat down.\nWe met Mordecai, the guide, at the gate.\nMordecai sang.")
        XCTAssertEqual(readings?.evidence, "We met Mordecai, the guide, at the gate.")
        // Nothing says who he is, or there is too little to read twice: nothing to ask.
        XCTAssertNil(StoryNames.readings(about: "Mordecai", in: [book[0]]))
        XCTAssertNil(StoryNames.readings(about: "Mordecai", in: ["Mordecai \u{2013} Incubus."]))
        // A long paragraph is cut to the sentences that name them.
        let long = prose(400) + "Then Zev, the agent, came in. " + prose(200)
        XCTAssertEqual(StoryNames.passages(about: "Zev", in: [long]).map(\.text), ["Then Zev, the agent, came in."])

        XCTAssertTrue(StoryNames.matters(uses: 5, acts: 3))
        XCTAssertFalse(StoryNames.matters(uses: 4, acts: 4))
        XCTAssertFalse(StoryNames.matters(uses: 20, acts: 3), "a term that is named often and seldom acts")
    }

    func testReadsWhatTheModelSaysSomeoneIs() {
        // What the model really sends: the name in place of the first label, lines nobody
        // asked for, "Unknown", scores, and what happened in one scene.
        XCTAssertEqual(StoryNames.claims(from: "Kind: cat, former child actor  \nRole: Princess Donut the Level 13", name: "Donut"), ["cat", "former child actor"])
        XCTAssertEqual(StoryNames.claims(from: "Signet: Half Naiad, Half High-Elf Summoner  \nRole: Tsarina", name: "Signet"), ["Half Naiad", "Half High-Elf Summoner", "Tsarina"])
        XCTAssertEqual(StoryNames.claims(from: "Kind: gnome, sleeping  \nRole: bopca, passed out", name: "Gordo"), ["gnome", "bopca", "passed out"])
        XCTAssertEqual(StoryNames.claims(from: "Kind: gnome, Unknown\nRole: Unknown", name: "Gordo"), ["gnome"])
        XCTAssertEqual(StoryNames.claims(from: "Kind: creature, level 50, bowing\nRole: manager\nTie: speaks to Carl", name: "Mordecai"), ["creature", "manager"])
        XCTAssertEqual(StoryNames.claims(from: "- **Kind**: a friend of the narrator\nKind: again", name: "Bea", narrator: "Carl"), ["a friend of Carl"])
        XCTAssertEqual(StoryNames.claims(from: "Kind: the one who was seen in the audience that night", name: "Zev"), [])
        XCTAssertEqual(StoryNames.claims(from: "Unknown", name: "Zev"), [])
        XCTAssertEqual(StoryNames.claims(from: "I'm sorry, I can't help with that.", name: "Zev"), [])
    }

    func testALineIsKeptOnlyWhenTwoReadingsAgreeAndTheBookBacksIt() {
        let book = "You are now Princess Donut the Former Child Actor Cat."
        let people: Set<String> = ["Donut", "Carl", "Mordecai"]
        // Both readings say it and the book has the words.
        XCTAssertEqual(StoryNames.settled(["cat", "former child actor"], ["former child actor cat"], evidence: book, besides: people), ["former child actor cat"])
        XCTAssertEqual(StoryNames.settled(["cat", "glowing thing"], ["a cat", "princess"], evidence: book, besides: people), ["cat"])
        // One reading alone is never enough.
        XCTAssertEqual(StoryNames.settled(["cat"], ["dinosaur"], evidence: book, besides: people), [])
        XCTAssertEqual(StoryNames.settled(["cat"], [], evidence: book, besides: people), [])
        // Both readings agree, but the book never says so of this name.
        XCTAssertEqual(StoryNames.settled(["mother"], ["mother"], evidence: book, besides: people), [])
        // Words that say nothing, and other people's names, don't make a claim.
        XCTAssertEqual(StoryNames.settled(["creature", "Mordecai"], ["creature", "Mordecai"], evidence: book + " creature Mordecai", besides: people), [])
        // "trains" and "trained" are one word; so are "actor" and "actors".
        XCTAssertEqual(StoryNames.settled(["child actors"], ["a child actor"], evidence: book, besides: people), ["child actors"])
        // What was settled before stays, and only something new is added, up to three.
        XCTAssertEqual(StoryNames.settled(["cat", "princess"], ["cat", "princess"], evidence: book, besides: people, keeping: ["cat"]), ["cat", "princess"])
        XCTAssertEqual(StoryNames.settled(["dog"], ["bird"], evidence: book, besides: people, keeping: ["cat"]), ["cat"])
        XCTAssertEqual(
            StoryNames.settled(["princess"], ["princess"], evidence: book, besides: people, keeping: ["cat", "actor", "child"]), ["cat", "actor", "child"]
        )

        XCTAssertEqual(StoryNames.line(["cat", "former child actor"]), "a cat, former child actor")
        XCTAssertEqual(StoryNames.line(["owner", "Ringmaster"]), "an owner, Ringmaster")
        XCTAssertEqual(StoryNames.line(["Incubus"]), "Incubus")
        XCTAssertEqual(StoryNames.line(["the innkeeper"]), "the innkeeper")
        XCTAssertNil(StoryNames.line([]))
    }

    func testTheNarratorIsCalledByName() {
        XCTAssertEqual(RecapText.naming("The narrator fled. Donut followed the narrator.", narrator: "Carl"), "Carl fled. Donut followed Carl.")
        XCTAssertEqual(RecapText.naming("The narrator fled.", narrator: nil), "The narrator fled.")
        XCTAssertEqual(RecapText.trimmed("The gate was shut. Nobody came for a long time.", to: 30), "The gate was shut.")
        XCTAssertEqual(RecapText.trimmed("Short.", to: 30), "Short.")
    }

    func testAPassageIsToldWhoIsInItAndOnlyTheOpeningOneWhatCameBefore() {
        var context = StoryContext(narrator: "Carl")
        context.before = "Chapter 2: The lemurs chased everyone through burning alleys."
        context.names = ["Mordecai": "the guide", "Zev": "their handler"]
        let passage = "At dawn Mordecai poured drinks inside the quiet tavern while everyone rested."

        let opening = context.background(for: passage, opening: true)
        XCTAssertTrue(opening.contains("Call the narrator Carl."))
        XCTAssertTrue(opening.contains("Just before this: Chapter 2: The lemurs chased"))
        XCTAssertTrue(opening.contains("- Mordecai: the guide"))
        XCTAssertFalse(opening.contains("Zev"))
        let later = context.background(for: passage, opening: false)
        XCTAssertFalse(later.contains("Just before this"))
        XCTAssertTrue(later.contains("- Mordecai: the guide"))

        XCTAssertEqual(StoryContext().background(for: passage, opening: true), "")
        XCTAssertEqual(Recapper.prompt("Text.", header: "From B, C:", context: StoryContext()), "From B, C:\n\nText.")
        XCTAssertTrue(Recapper.prompt(passage, header: "From B, C:", context: context).hasSuffix("The passage to recap:\n\(passage)"))
    }

    func testASentenceThatRetellsTheChapterBeforeIsDropped() {
        var context = StoryContext()
        context.before = "Chapter 2: The lemurs chased everyone through burning alleys."
        let passage = "At dawn Mordecai poured drinks inside the quiet tavern while everyone rested."
        XCTAssertEqual(
            context.withoutRetelling("The lemurs chased everyone through burning alleys. Mordecai poured drinks inside the tavern.", passage: passage),
            "Mordecai poured drinks inside the tavern."
        )
        XCTAssertEqual(context.withoutRetelling("Mordecai poured drinks.", passage: passage), "Mordecai poured drinks.")
        // If that would leave nothing, the reply stands.
        XCTAssertEqual(context.withoutRetelling("The lemurs chased everyone through burning alleys.", passage: passage),
                       "The lemurs chased everyone through burning alleys.")
    }
}

final class StoryMatterTests: XCTestCase {
    private let contents = (1 ... 12).map { "Chapter \($0): The Part Where Thing \($0) Happens" }

    private func section(_ title: String, _ text: String, landmarks: [(type: String, atStart: Bool)] = [], linear: Bool = true) -> StoryMatter.Section {
        StoryMatter.Section(title: title, text: text, landmarks: landmarks, linear: linear, contents: contents)
    }

    func testAChapterIsStory() {
        XCTAssertTrue(StoryMatter.isStory(section("Chapter 1: The Part Where Thing 1 Happens", prose(9_000))))
    }

    func testTheCopyrightPageAndContentsAreNotStoryByTitle() {
        XCTAssertFalse(StoryMatter.isStory(section("Copyright", prose(900))))
        XCTAssertFalse(StoryMatter.isStory(section("Table of Contents", prose(900))))
        XCTAssertFalse(StoryMatter.isStory(section("CONTENTS", prose(900))))
        XCTAssertFalse(StoryMatter.isStory(section("Also by Matt Dinniman", prose(900))))
        XCTAssertFalse(StoryMatter.isStory(section("Acknowledgments", prose(3_000))))
        XCTAssertTrue(StoryMatter.isStory(section("The Copy Room", prose(3_000))), "only whole titles or their openings count")
        XCTAssertFalse(StoryMatter.isStory(section("Mailing List! Patreon! Reddit! Twitter! Spotify!?", prose(561))))
        XCTAssertTrue(StoryMatter.isStory(section("The Newsletter", prose(30_000))), "a long chapter keeps its title")
    }

    func testALandmarkSaysWhatASectionIs() {
        XCTAssertFalse(StoryMatter.isStory(section("Page 4", prose(900), landmarks: [(type: "copyright-page", atStart: true)])))
        XCTAssertFalse(StoryMatter.isStory(section("", prose(2_000), landmarks: [(type: "toc", atStart: false)])))
        XCTAssertTrue(StoryMatter.isStory(section("Chapter 1", prose(9_000), landmarks: [(type: "bodymatter", atStart: true)])))
        // A whole book in one file, with its contents list at the top, is still the story.
        XCTAssertTrue(StoryMatter.isStory(section("Book", prose(60_000), landmarks: [(type: "toc", atStart: false)])))
        XCTAssertFalse(StoryMatter.isStory(section("Notes", prose(2_000), linear: false)))
    }

    func testAListOfTheChaptersIsAContentsPageWhateverItsTitle() {
        let list = contents.joined(separator: "\n")
        XCTAssertFalse(StoryMatter.isStory(section("Dungeon Crawler Carl", list)))
        // A chapter that mentions another chapter's title or two is not a contents page.
        XCTAssertTrue(StoryMatter.isStory(section("Chapter 5", prose(3_000) + contents[0] + " " + contents[1])))
    }

    func testARightsPageIsNotStoryWhateverItsTitle() {
        let page = "This is a work of fiction. Copyright \u{00A9} 2022 by the author. All rights reserved. ISBN 978-1-2345-6789-7. Printed in the United States of America."
        XCTAssertFalse(StoryMatter.isStory(section("Untitled", page)))
        XCTAssertTrue(StoryMatter.isStory(section("Chapter 2", prose(8_000) + " All rights reserved, he said. ISBN numbers were on the box.")),
                      "a long chapter that happens to say so is still a chapter")
    }
}

final class SeriesMemoryTests: XCTestCase {
    private func book(_ title: String, series: LocalSeries? = nil, key: String? = nil) -> LocalBook {
        var book = LocalBook(id: UUID(), fileName: "\(title).epub", title: title, authors: [], addedAt: Date())
        book.bookKey = key ?? title
        book.series = series
        return book
    }

    func testEarlierBooksOfTheSeriesComeInReadingOrder() {
        let one = book("Dungeon Crawler Carl", series: .init(key: "dungeoncrawlercarl", position: 1))
        let two = book("Carl's Doomsday Scenario", series: .init(key: "dungeoncrawlercarl", position: 2))
        let three = book("The Dungeon Anarchist's Cookbook", series: .init(key: "dungeoncrawlercarl", position: 3))
        let other = book("Mistborn", series: .init(key: "mistborn", position: 1))
        let unnumbered = book("A Side Story", series: .init(key: "dungeoncrawlercarl", position: nil))
        let all = [three, other, two, unnumbered, one]

        XCTAssertEqual(LibraryStore.earlier(in: all, than: three).map(\.title), ["Dungeon Crawler Carl", "Carl's Doomsday Scenario"])
        XCTAssertEqual(LibraryStore.earlier(in: all, than: one), [])
        XCTAssertEqual(LibraryStore.earlier(in: all, than: unnumbered), [], "no number, no telling what comes before it")
        XCTAssertEqual(LibraryStore.earlier(in: all, than: other), [])

        // A file that isn't linked to the shelf goes by its title.
        let first = book("The Final Empire (Mistborn #1)")
        let second = book("The Well of Ascension (Mistborn #2)")
        XCTAssertEqual(LibraryStore.earlier(in: [second, first], than: second).map(\.title), ["The Final Empire (Mistborn #1)"])
    }

    func testGathersWhoIsWhoTheNarratorAndHowTheLastBookWent() {
        var one = RecapCache()
        one.names = [
            "Mordecai": .init(about: "the guide", aboutFrom: 3, chapters: [3]),
            "Zev": .init(about: "their handler.", aboutFrom: 5, chapters: [5]),
            "Nobody": .init(about: nil, aboutFrom: nil, chapters: [1]),
        ]
        one.cast = .init(narrator: "Carl")
        var two = RecapCache()
        two.names = ["Mordecai": .init(about: "the manager", aboutFrom: 1, chapters: [1])]
        two.chapters = [
            4: .init(title: "Four", summary: "The narrator left the floor. More happened.", length: 10),
            2: .init(title: "Two", summary: "They crossed the third floor.", length: 10),
        ]
        two.cast = .init(narrator: "Carl")

        let memory = SeriesMemory.gather([(title: "Book One", cache: one), (title: "Book Two", cache: two)])
        XCTAssertEqual(memory.names, [
            "Mordecai": "the manager. Known from Book Two.",
            "Zev": "their handler. Known from Book One.",
        ])
        XCTAssertEqual(memory.narrator, "Carl")
        XCTAssertEqual(memory.previously, "In Book Two: They crossed the third floor. Carl left the floor.")
        XCTAssertEqual(SeriesMemory.gather([]), SeriesMemory())
    }
}

final class RecapPlanTests: XCTestCase {
    private func entry(_ length: Int, informed: Bool? = true, recipe: Int? = RecapText.recipe) -> RecapCache.Entry {
        .init(title: "T", summary: "S", length: length, informed: informed, recipe: recipe)
    }

    func testARecapMadeTheOldWayShowsButIsMadeAgain() {
        let old = entry(5_000, recipe: nil)
        XCTAssertEqual(RecapPlan.status(length: 5_000, complete: true, entry: old, failure: nil, refreshAfter: 2_000),
                       .init(shown: old, need: .make))
        XCTAssertNotEqual(RecapText.pieceKey(0, "Some text."), "0:10", "pieces made the old way aren't reused")
    }

    func testARecapMadeOnItsOwnShowsButIsMadeAgainWithTheStory() {
        let alone = entry(5_000, informed: nil)
        let status = RecapPlan.status(length: 5_000, complete: true, entry: alone, failure: nil, refreshAfter: 2_000)
        XCTAssertEqual(status, .init(shown: alone, need: .make))
    }

    func testNeverShowsARecapOfMoreThanTheReaderHasRead() {
        // The reader's place was moved back to 1,000 characters into a chapter whose saved
        // recap covers 3,000 (or the whole chapter): showing it would spoil.
        let behind = RecapPlan.status(length: 1_000, complete: false, entry: entry(3_000), failure: nil, refreshAfter: 2_000)
        XCTAssertNil(behind.shown)
        XCTAssertEqual(behind.need, .make)
    }

    func testFinishedChaptersAreFreshOnlyWhenTheRecapCoversAllOfThem() {
        let done = RecapPlan.status(length: 5_000, complete: true, entry: entry(5_000), failure: nil, refreshAfter: 2_000)
        XCTAssertEqual(done, .init(shown: entry(5_000), need: .nothing))
        // A "so far" recap from before the chapter was finished still shows while it's redone.
        let early = RecapPlan.status(length: 5_000, complete: true, entry: entry(4_800), failure: nil, refreshAfter: 2_000)
        XCTAssertEqual(early, .init(shown: entry(4_800), need: .make))
    }

    func testTheChapterBeingReadIsRedoneOnceTheReaderIsFarEnoughPastIt() {
        let near = RecapPlan.status(length: 4_000, complete: false, entry: entry(3_000), failure: nil, refreshAfter: RecapPlan.refreshAfterEager)
        XCTAssertEqual(near.need, .nothing)
        let far = RecapPlan.status(length: 5_500, complete: false, entry: entry(3_000), failure: nil, refreshAfter: RecapPlan.refreshAfterEager)
        XCTAssertEqual(far, .init(shown: entry(3_000), need: .make))
        // In the background it waits for a whole new piece.
        let quiet = RecapPlan.status(length: 5_500, complete: false, entry: entry(3_000), failure: nil, refreshAfter: RecapPlan.refreshAfterQuiet)
        XCTAssertEqual(quiet.need, .nothing)
    }

    func testAChapterThatKeepsFailingWaitsForTheReader() {
        func status(_ attempts: Int, reason: RecapFailure = .declined, triedLength: Int = 5_000) -> RecapPlan.Status {
            RecapPlan.status(
                length: 5_000, complete: true, entry: nil,
                failure: .init(length: triedLength, attempts: attempts, reason: reason), refreshAfter: 2_000
            )
        }
        XCTAssertEqual(status(1).need, .make)
        XCTAssertEqual(status(2).need, .make)
        XCTAssertEqual(status(3).need, .blocked(.declined))
        XCTAssertEqual(status(1, reason: .language).need, .blocked(.language))
        // More of the chapter has been read since it failed: that's a new try.
        XCTAssertEqual(status(3, triedLength: 2_000).need, .make)
    }
}

final class RecapWorkerTests: XCTestCase {
    /// A book read up to the end of the last chapter given (or part-way, when not complete).
    private func source(_ key: String, _ chapters: [(text: String, complete: Bool)]) -> StorySource {
        StorySource(
            bookKey: key,
            bookTitle: "The Book",
            chapters: chapters.enumerated().map { .init(index: $0.offset, title: "Chapter \($0.offset + 1)", text: $0.element.text, complete: $0.element.complete) },
            readPercent: 50,
            limitLabel: "Only from the 100 pages you've read"
        )
    }

    private func newBookKey() -> String {
        let key = "recap-test-\(UUID().uuidString)"
        addTeardownBlock { try? FileManager.default.removeItem(at: RecapCache.url(for: key)) }
        return key
    }

    @MainActor
    private func makeWorker(_ script: Script, vary: Script? = nil, quietly: Bool = true) -> RecapWorker {
        RecapWorker(generate: script.generate, vary: vary?.generate, mayWorkQuietly: { quietly }, quietPause: .zero, busyPause: .zero)
    }

    /// The chapters recap prompts were for, in the order they were asked.
    private func chaptersRecapped(_ script: Script) -> [String] {
        script.recapPrompts.map { Script.chapter(of: $0) }
    }

    @MainActor
    func testAChaptersOpeningPassageIsToldHowTheOneBeforeWent() async {
        let book = source(newBookKey(), [(prose(1_000), true), (prose(7_000), true), (prose(1_000), false)])
        let script = Script.story()
        let worker = makeWorker(script)
        worker.refresh(book, eager: false)
        await worker.idle()

        XCTAssertEqual(chaptersRecapped(script), ["Chapter 1", "Chapter 2", "Chapter 2", "Chapter 3"])
        let prompts = script.recapPrompts
        XCTAssertFalse(prompts[0].contains("Background"), "nothing comes before the first chapter")
        XCTAssertTrue(prompts[1].contains("Just before this: Chapter 1: Chapter 1 happened."))
        XCTAssertFalse(prompts[2].contains("Background"), "only a chapter's opening passage is told what came before")
        XCTAssertTrue(prompts[3].contains("Just before this: Chapter 2: Chapter 2 happened."))
        XCTAssertFalse(prompts[3].contains("Chapter 1 happened"), "the story so far is not retold to it")
        XCTAssertEqual(worker.cards.map(\.summary), ["Chapter 1 happened.", "Chapter 2 happened. Chapter 2 happened.", "Chapter 3 happened."])
        XCTAssertEqual(worker.cards.map(\.state), [.ready, .ready, .ready])
    }

    @MainActor
    func testWithTheSheetOpenTheNewestChapterGetsAQuickRecapFirst() async {
        let key = newBookKey()
        let book = source(key, [(prose(1_000), true), (prose(1_000), true), (prose(1_000), false)])
        let script = Script.story()
        let worker = makeWorker(script)
        worker.refresh(book, eager: true)
        await worker.idle()

        XCTAssertEqual(chaptersRecapped(script), ["Chapter 3", "Chapter 1", "Chapter 2", "Chapter 3"])
        XCTAssertFalse(script.recapPrompts[0].contains("Background"), "the quick one is made on its own")
        XCTAssertTrue(script.recapPrompts[3].contains("Just before this: Chapter 2"))
        XCTAssertEqual(worker.cards.map(\.state), [.ready, .ready, .ready])
        XCTAssertEqual(RecapCache.load(bookKey: key).chapters[2]?.informed, true)
    }

    @MainActor
    func testSomeoneWhoComesBackAfterALongAbsenceIsStillKnown() async {
        let key = newBookKey()
        let first = mordecaiChapter()
        let second = prose(400) + "Soon Mordecai waved again and Mordecai left. " + prose(300)
        let last = prose(500) + "At last Mordecai came back and we thanked Mordecai. " + prose(200)
        var chapters: [(text: String, complete: Bool)] = [(text: first, complete: true), (text: second, complete: true)]
        for _ in 0 ..< 4 { chapters.append((text: prose(800), complete: true)) }
        chapters.append((text: last, complete: true))
        let book = source(key, chapters)
        let script = Script.story(describe: "Kind: a man\nRole: guide")
        let worker = makeWorker(script)
        worker.refresh(book, eager: false)
        await worker.idle()

        XCTAssertEqual(script.prompts(.describe).count, 2, "asked twice, in the chapter where the name first matters")
        XCTAssertTrue(script.prompts(.describe).allSatisfy { $0.contains("Name: Mordecai") })
        XCTAssertTrue(script.prompts(.describe).allSatisfy { $0.contains("We met Mordecai, the guide, at the gate.") })
        XCTAssertNotEqual(script.prompts(.describe)[0], script.prompts(.describe)[1], "two different readings")
        let prompts = script.recapPrompts
        XCTAssertEqual(prompts.count, 7)
        XCTAssertFalse(prompts[0].contains("Who's who"), "a chapter isn't told about itself")
        XCTAssertTrue(prompts[1].contains("Mordecai waved again"))
        XCTAssertFalse(prompts[1].contains("Who's who"), "someone seen a chapter ago needs no reminder")
        // "a man" is not something the book says of him; "guide" is.
        XCTAssertTrue(prompts[6].contains("- Mordecai: a guide. Not seen since Chapter 2."))
        XCTAssertEqual(RecapCache.load(bookKey: key).names?["Mordecai"]?.chapters, [0, 1, 6])

        // The question box is told who he is and where he appears.
        let notes = worker.notes(for: "who is mordecai again?")
        XCTAssertTrue(notes.contains("- Mordecai: a guide"))
        XCTAssertTrue(notes.contains("Chapters that mention Mordecai:\nChapter 1: Chapter 1 happened."))
        XCTAssertTrue(notes.contains("The latest chapters:"))
    }

    @MainActor
    func testAPassingMentionCountsAsSeeingSomeoneAgain() async {
        let key = newBookKey()
        let first = mordecaiChapter()
        var chapters: [(text: String, complete: Bool)] = [(text: first, complete: true)]
        for _ in 0 ..< 3 { chapters.append((text: prose(800), complete: true)) }
        // Only talked about, once a chapter: not enough to find the name afresh.
        chapters.append((text: prose(400) + "That night I thought of Mordecai for a while. " + prose(300), complete: true))
        chapters.append((text: prose(400) + "Nobody had word of Mordecai yet. " + prose(300), complete: true))
        let book = source(key, chapters)
        let script = Script.story(describe: "Kind: a man\nRole: guide")
        let worker = makeWorker(script)
        worker.refresh(book, eager: false)
        await worker.idle()

        let prompts = script.recapPrompts
        XCTAssertEqual(prompts.count, 6)
        XCTAssertTrue(prompts[4].contains("- Mordecai: a guide. Not seen since Chapter 1."))
        XCTAssertTrue(prompts[5].contains("word of Mordecai"))
        XCTAssertFalse(prompts[5].contains("Who's who"), "he was mentioned a chapter ago: no reminder again")
        XCTAssertEqual(RecapCache.load(bookKey: key).names?["Mordecai"]?.chapters, [0, 4, 5])
    }

    @MainActor
    func testReadingsThatDisagreeSaveNothingAndAreTriedAgainLater() async {
        let key = newBookKey()
        let book = source(key, [(mordecaiChapter(), true), (moreOfMordecai(2), true), (moreOfMordecai(3), true)])
        let calls = Counter()
        let script = Script { instructions, prompt in
            switch Script.kind(instructions) {
            case .describe:
                // The first two readings disagree; after that they agree.
                return calls.next() == 2 ? "Kind: a man\nRole: baker" : "Kind: a man\nRole: guide"
            case .recap: return "\(Script.chapter(of: prompt)) happened."
            default: return "None"
            }
        }
        let worker = makeWorker(script)
        worker.refresh(Self.upTo(1, of: book), eager: false)
        await worker.idle()
        var entry = RecapCache.load(bookKey: key).names?["Mordecai"]
        XCTAssertEqual(script.prompts(.describe).count, 2)
        XCTAssertNil(entry?.about, "no line beats a wrong line")
        XCTAssertEqual(entry?.weighed, 5)

        // Two more mentions aren't enough to ask again; double the mentions are.
        worker.refresh(Self.upTo(2, of: book), eager: false)
        await worker.idle()
        XCTAssertEqual(script.prompts(.describe).count, 2)
        worker.refresh(book, eager: false)
        await worker.idle()
        entry = RecapCache.load(bookKey: key).names?["Mordecai"]
        XCTAssertEqual(script.prompts(.describe).count, 4)
        XCTAssertEqual(entry?.about, "a guide")
        XCTAssertEqual(entry?.claims, ["guide"])
        XCTAssertEqual(entry?.aboutFrom, 2)
        XCTAssertEqual(entry?.aboutUses, 10)
        XCTAssertEqual(entry?.asked, 2)
    }

    @MainActor
    func testALineTheBookDoesNotBackIsDropped() async {
        let key = newBookKey()
        // Both readings say the same thing, but nothing in the book says it of him.
        let script = Script.story(describe: "Kind: wizard\nRole: king")
        let worker = makeWorker(script)
        worker.refresh(source(key, [(mordecaiChapter(), true)]), eager: false)
        await worker.idle()
        XCTAssertEqual(script.prompts(.describe).count, 2)
        XCTAssertNil(RecapCache.load(bookKey: key).names?["Mordecai"]?.about)

        // And when the book never says who someone is, the model isn't asked at all.
        let unsaid = prose(300) + "\nMordecai waved and Mordecai laughed.\nThen Mordecai left.\nLater Mordecai sat.\nMordecai slept.\n"
        let quiet = Script.story(describe: "Kind: wizard")
        let other = makeWorker(quiet)
        other.refresh(source(newBookKey(), [(unsaid, true)]), eager: false)
        await other.idle()
        XCTAssertEqual(quiet.prompts(.describe).count, 0)
    }

    @MainActor
    func testALineIsCheckedAgainAsSomeoneAppearsMoreAndOnlyEverFromWhatHasBeenRead() async {
        let key = newBookKey()
        let book = source(key, [
            (mordecaiChapter(), true),
            (moreOfMordecai(5, opening: "Mordecai was a baker once.\n"), true),
            (moreOfMordecai(12, opening: "Mordecai, the traitor, smiled.\n"), true),
        ])
        let calls = Counter()
        let script = Script { instructions, prompt in
            switch Script.kind(instructions) {
            case .describe:
                switch calls.next() {
                case 1, 2: return "Kind: a man\nRole: guide"
                case 3, 4: return "Kind: baker\nRole: guide"
                // In the last chapter the two readings disagree.
                case 5: return "Kind: traitor"
                default: return "Kind: guide"
                }
            case .recap: return "\(Script.chapter(of: prompt)) happened."
            default: return "None"
            }
        }
        let worker = makeWorker(script)
        worker.refresh(Self.upTo(1, of: book), eager: false)
        await worker.idle()
        XCTAssertEqual(RecapCache.load(bookKey: key).names?["Mordecai"]?.about, "a guide")

        worker.refresh(book, eager: false)
        await worker.idle()
        let asked = script.prompts(.describe)
        XCTAssertEqual(asked.count, 6, "twice a chapter: his mentions doubled each time")
        // A reading is made of everything read so far and nothing after it.
        XCTAssertFalse(asked[0].contains("baker") || asked[1].contains("baker"))
        XCTAssertTrue(asked[2].contains("We met Mordecai, the guide, at the gate.") && asked[2].contains("Mordecai was a baker once."))
        XCTAssertFalse(asked[..<4].contains(where: { $0.contains("traitor") }), "the next chapter isn't read ahead")
        XCTAssertTrue(asked[4].contains("Mordecai, the traitor, smiled."))

        let entry = RecapCache.load(bookKey: key).names?["Mordecai"]
        XCTAssertEqual(entry?.claims, ["guide", "baker"], "what was settled stays; the new claim is added")
        XCTAssertEqual(entry?.about, "a guide, baker")
        XCTAssertEqual(entry?.claimsFrom, [0, 1], "the readings that disagreed in the last chapter changed nothing")
        XCTAssertEqual(entry?.aboutFrom, 0)
        // A chapter is only told what was settled before it.
        XCTAssertNil(entry?.line(before: 0))
        XCTAssertEqual(entry?.line(before: 1), "a guide")
        XCTAssertEqual(entry?.line(before: 2), "a guide, baker")
        XCTAssertEqual(entry?.aboutUses, 11)
        XCTAssertEqual(entry?.weighed, 24)
        XCTAssertEqual(entry?.asked, 3)
        // The recap of the chapter after a line was written is the first that may use it.
        XCTAssertFalse(script.recapPrompts.contains(where: { $0.contains("Who's who") }), "he is in every chapter: no reminder")
        XCTAssertTrue(worker.notes(for: "who is Mordecai?").contains("- Mordecai: a guide, baker"))
    }

    @MainActor
    func testSomeoneKnownFromAnEarlierBookKeepsThatLine() async {
        let earlierKey = newBookKey()
        var earlier = RecapCache()
        earlier.names = ["Mordecai": .init(about: "the guide who trains them", aboutFrom: 3, chapters: [3])]
        earlier.save(bookKey: earlierKey)

        let key = newBookKey()
        var book = source(key, [(mordecaiChapter(), true), (moreOfMordecai(5), true)])
        book.earlierBooks = [.init(bookKey: earlierKey, title: "Book One")]
        let script = Script.story(describe: "Kind: a man\nRole: guide")
        let worker = makeWorker(script)
        worker.refresh(book, eager: false)
        await worker.idle()

        XCTAssertEqual(script.prompts(.describe).count, 0, "not described afresh")
        XCTAssertNil(RecapCache.load(bookKey: key).names?["Mordecai"]?.about)
        XCTAssertTrue(worker.notes(for: "who is Mordecai?").contains("- Mordecai: the guide who trains them. Known from Book One."))
    }

    @MainActor
    func testACacheFromBeforeLinesWereCheckedStillLoads() async throws {
        // A name as it was saved before there were claims, tallies or a second reading.
        let saved = #"{"about":"the guide who trains them","aboutFrom":0,"chapters":[0],"asked":1}"#
        let old = try JSONDecoder().decode(RecapCache.Name.self, from: Data(saved.utf8))
        XCTAssertEqual(old, .init(about: "the guide who trains them", aboutFrom: 0, chapters: [0], asked: 1))
        XCTAssertNil(old.claims)
        XCTAssertEqual(old.line(before: 1), "the guide who trains them")
        XCTAssertNil(old.line(before: 0))
        XCTAssertEqual(old.total, .init(uses: 0, acts: 0))

        let key = newBookKey()
        var cache = RecapCache()
        cache.names = ["Mordecai": old]
        cache.indexed = [0: mordecaiChapter().count]
        cache.save(bookKey: key)
        XCTAssertEqual(RecapCache.load(bookKey: key).names?["Mordecai"], old)

        // The old line is used as it is until two readings agree on a new one.
        let calls = Counter()
        let script = Script { instructions, prompt in
            switch Script.kind(instructions) {
            case .describe: return calls.next() == 1 ? "Kind: baker" : "Kind: a man\nRole: guide"
            case .recap: return "\(Script.chapter(of: prompt)) happened."
            default: return "None"
            }
        }
        let book = source(key, [(mordecaiChapter(), true), (moreOfMordecai(5), true), (moreOfMordecai(5), true)])
        let worker = makeWorker(script)
        worker.refresh(Self.upTo(2, of: book), eager: false)
        await worker.idle()
        XCTAssertEqual(RecapCache.load(bookKey: key).names?["Mordecai"]?.about, "the guide who trains them", "readings that disagree leave it")
        worker.refresh(book, eager: false)
        await worker.idle()
        let entry = RecapCache.load(bookKey: key).names?["Mordecai"]
        XCTAssertEqual(entry?.about, "a guide")
        XCTAssertEqual(entry?.claims, ["guide"])
        XCTAssertEqual(entry?.aboutFrom, 2)
        XCTAssertNil(entry?.line(before: 2))
        XCTAssertEqual(entry?.line(before: 3), "a guide")
    }

    /// The first `count` chapters of a book, as when the reader has got that far.
    private static func upTo(_ count: Int, of book: StorySource) -> StorySource {
        var part = StorySource(
            bookKey: book.bookKey, bookTitle: book.bookTitle, chapters: Array(book.chapters.prefix(count)),
            readPercent: book.readPercent, limitLabel: book.limitLabel
        )
        part.earlierBooks = book.earlierBooks
        return part
    }

    @MainActor
    func testALaterBookKnowsThePeopleAndNarratorOfTheEarlierOnes() async {
        let earlierKey = newBookKey()
        var earlier = RecapCache()
        earlier.names = ["Mordecai": .init(about: "the guide who trains them", aboutFrom: 3, chapters: [3])]
        earlier.cast = .init(narrator: "Carl")
        earlier.chapters = [9: .init(title: "Last", summary: "They reached the stairs.", length: 10)]
        earlier.save(bookKey: earlierKey)

        var book = source(newBookKey(), [(prose(500) + "At last Mordecai came back and we thanked Mordecai. " + prose(200), true)])
        book.earlierBooks = [.init(bookKey: earlierKey, title: "Book One")]
        let script = Script.story()
        let worker = makeWorker(script)
        worker.refresh(book, eager: false)
        XCTAssertEqual(worker.narrator, "Carl", "known before a page of this book is recapped")
        await worker.idle()

        let prompt = script.recapPrompts[0]
        XCTAssertTrue(prompt.contains("Call the narrator Carl."))
        XCTAssertTrue(prompt.contains("- Mordecai: the guide who trains them. Known from Book One."))
        // How the last book went is for questions, not for recaps to retell.
        XCTAssertFalse(prompt.contains("They reached the stairs"))
        XCTAssertTrue(worker.notes(for: "who is Mordecai?").contains("Earlier in the series: In Book One: They reached the stairs."))

        // The reader's own word still wins.
        worker.setNarrator("")
        XCTAssertNil(worker.narrator)
        await worker.idle()
        XCTAssertFalse(script.recapPrompts.last?.contains("Call the narrator") ?? true)
    }

    @MainActor
    func testQuestionsGetTheStoryInOutlineStraightFromTheRecaps() async {
        let book = source(newBookKey(), (0 ..< 9).map { _ in (text: prose(800), complete: true) })
        let script = Script.story()
        let changed = Script { _, _ in "Something else happened." }
        let worker = makeWorker(script, vary: changed)
        worker.refresh(book, eager: false)
        await worker.idle()
        XCTAssertEqual(script.calls.count, 9, "one recap a chapter; the outline needs no call of its own")

        let outline = "The story so far: Chapter 1 happened. Chapter 2 happened. Chapter 3 happened. Chapter 4 happened. Chapter 5 happened. Chapter 6 happened."
        XCTAssertTrue(worker.notes(for: "what happened?").contains(outline))
        XCTAssertTrue(worker.notes(for: "what happened?").contains("The latest chapters:\nChapter 7: Chapter 7 happened."))

        // A redone recap is in the outline at once: there is no digest to go stale.
        worker.redo(0)
        await worker.idle()
        XCTAssertTrue(worker.notes(for: "what happened?").contains("The story so far: Something else happened. Chapter 2 happened."))
    }

    @MainActor
    func testTheNarratorIsFoundNamedAndCanBeCorrected() async {
        let key = newBookKey()
        let book = source(key, [(firstPersonStory(rounds: 45), true), (prose(1_000), true)])
        let script = Script { instructions, _ in
            switch Script.kind(instructions) {
            case .narrator: return "Carl"
            case .recap: return "The narrator ran on."
            case .describe: return "Unknown"
            default: return "Nothing."
            }
        }
        let worker = makeWorker(script)
        worker.refresh(book, eager: false)
        await worker.idle()

        XCTAssertEqual(worker.narrator, "Carl")
        XCTAssertTrue(worker.firstPerson)
        XCTAssertTrue(script.recapPrompts.allSatisfy { $0.contains("Call the narrator Carl.") })
        XCTAssertEqual(worker.cards.last?.summary, "Carl ran on.")
        let looks = script.prompts(.narrator).count
        XCTAssertGreaterThanOrEqual(looks, 2)

        worker.setNarrator(" Karl ")
        XCTAssertEqual(worker.narrator, "Karl")
        await worker.idle()
        XCTAssertEqual(worker.cards.map(\.state), [.ready, .ready])
        XCTAssertEqual(worker.cards.last?.summary, "Karl ran on.")
        XCTAssertTrue(script.recapPrompts.last?.contains("Call the narrator Karl.") == true)
        XCTAssertEqual(script.prompts(.narrator).count, looks, "the reader's word is final")
        XCTAssertEqual(RecapCache.load(bookKey: key).cast?.chosenByReader, true)
    }

    @MainActor
    func testRecapsSavedTheOldWayStayUpWhileEachIsMadeAgainOldestFirst() async {
        let key = newBookKey()
        let texts = [prose(1_000, about: "harbour"), prose(1_000, about: "mountain"), prose(1_000, about: "desert")]
        let book = source(key, texts.map { ($0, true) })
        // As a phone saved them before recaps recorded how they were made.
        var saved = RecapCache()
        for (index, text) in texts.enumerated() {
            saved.chapters[index] = .init(title: "Chapter \(index + 1)", summary: "Old \(index + 1).", length: text.count, informed: true)
            saved.pieces = (saved.pieces ?? [:]).merging([index: ["0:\(text.count)+": .init(summary: "Old piece.")]]) { $1 }
        }
        saved.save(bookKey: key)

        let script = Script()
        let worker = makeWorker(script)
        worker.refresh(book, eager: false)
        XCTAssertEqual(worker.cards.map(\.summary), ["Old 1.", "Old 2.", "Old 3."], "the old ones show meanwhile")
        await worker.idle()

        XCTAssertEqual(script.recapPrompts.map { $0.contains("desert") ? "desert" : $0.contains("mountain") ? "mountain" : "harbour" },
                       ["harbour", "mountain", "desert"], "every chapter is asked for again, oldest first, old pieces unused")
        XCTAssertEqual(worker.cards.map(\.state), [.ready, .ready, .ready])
        XCTAssertFalse(worker.cards.contains { $0.summary?.hasPrefix("Old") ?? true })
        let cache = RecapCache.load(bookKey: key)
        XCTAssertEqual((0 ..< 3).map { cache.chapters[$0]?.recipe }, [RecapText.recipe, RecapText.recipe, RecapText.recipe])

        // And only once: the next time the book opens nothing is asked.
        let silent = Script { _, _ in throw RecapFailure.unknown }
        let reopened = makeWorker(silent)
        reopened.refresh(book, eager: true)
        await reopened.idle()
        XCTAssertEqual(silent.calls.count, 0)
    }

    @MainActor
    func testRecapsEveryChapterReadInOrderAndKeepsThemForNextTime() async {
        let key = newBookKey()
        let book = source(key, [
            (prose(1_000, about: "harbour"), true),
            (prose(1_000, about: "mountain"), true),
            (prose(1_000, about: "desert"), false),
        ])
        let script = Script()
        let worker = makeWorker(script)
        worker.refresh(book, eager: false)
        XCTAssertEqual(worker.cards.map(\.summary), [nil, nil, nil])
        await worker.idle()

        XCTAssertEqual(worker.cards.map(\.state), [.ready, .ready, .ready])
        XCTAssertTrue(worker.cards.allSatisfy { $0.summary != nil })
        XCTAssertEqual(script.recapPrompts.map { $0.contains("desert") ? "desert" : $0.contains("mountain") ? "mountain" : "harbour" },
                       ["harbour", "mountain", "desert"])
        XCTAssertNil(worker.workingIndex)

        // The next time the book opens the recaps are simply there.
        let silent = Script { _, _ in throw RecapFailure.unknown }
        let reopened = makeWorker(silent)
        reopened.refresh(book, eager: true)
        await reopened.idle()
        XCTAssertEqual(reopened.cards.map(\.state), [.ready, .ready, .ready])
        XCTAssertEqual(reopened.cards.map(\.summary), worker.cards.map(\.summary))
        XCTAssertEqual(silent.calls.count, 0)
    }

    @MainActor
    func testBackgroundWorkWaitsWhenThePhoneIsSavingPower() async {
        let book = source(newBookKey(), [(prose(1_000), true)])
        let script = Script()
        let worker = makeWorker(script, quietly: false)
        worker.refresh(book, eager: false)
        await worker.idle()
        XCTAssertEqual(script.calls.count, 0)
        XCTAssertEqual(worker.cards.map(\.state), [.waiting])

        // Opening the sheet is the reader asking: it goes ahead.
        worker.refresh(book, eager: true)
        await worker.idle()
        XCTAssertEqual(worker.cards.map(\.state), [.ready])
    }

    @MainActor
    func testADeclinedChapterIsNotHammeredAndCanBeTriedAgain() async {
        let key = newBookKey()
        let book = source(key, [("The GORE chapter. " + prose(900), true), (prose(1_000), true)])
        let script = Script { _, prompt in
            if prompt.contains("GORE") { throw RecapFailure.declined }
            return "Recap of \(prompt.count)."
        }
        let worker = makeWorker(script)
        worker.refresh(book, eager: true)
        await worker.idle()
        // The chapter after it is still recapped, without it.
        XCTAssertEqual(worker.cards.map(\.state), [.failed(.declined), .ready])
        XCTAssertEqual(script.recapPrompts.filter { $0.contains("GORE") }.count, 1)

        // Opening the sheet again tries again, up to three times in all, then waits.
        for _ in 0 ..< 4 {
            worker.refresh(book, eager: true)
            await worker.idle()
        }
        XCTAssertEqual(script.recapPrompts.filter { $0.contains("GORE") }.count, RecapPlan.maxAttempts)
        XCTAssertEqual(worker.cards[0].state, .failed(.declined))
        XCTAssertEqual(RecapCache.load(bookKey: key).failures?[0]?.attempts, RecapPlan.maxAttempts)

        // "Try again" on the card.
        script.answer { _, prompt in "Recap of \(prompt.count)." }
        worker.redo(0)
        await worker.idle()
        XCTAssertEqual(worker.cards.map(\.state), [.ready, .ready])
        XCTAssertNil(RecapCache.load(bookKey: key).failures?[0])
    }

    @MainActor
    func testABusyModelStallsWithoutMarkingChaptersFailed() async {
        let key = newBookKey()
        let book = source(key, [(prose(1_000), true)])
        let script = Script { _, _ in throw RecapFailure.busy }
        let worker = makeWorker(script)
        worker.refresh(book, eager: false)
        await worker.idle()
        XCTAssertEqual(worker.stalled, .busy)
        XCTAssertEqual(worker.cards.map(\.state), [.waiting])
        XCTAssertNil(RecapCache.load(bookKey: key).failures?[0])

        script.answer { _, prompt in "Recap of \(prompt.count)." }
        worker.resume()
        await worker.idle()
        XCTAssertNil(worker.stalled)
        XCTAssertEqual(worker.cards.map(\.state), [.ready])
    }

    @MainActor
    func testMovingYourPlaceBackHidesRecapsOfWhatIsNowAhead() async {
        let key = newBookKey()
        let chapterTwo = prose(4_000, about: "mountain")
        let script = Script()
        let first = makeWorker(script)
        first.refresh(source(key, [(prose(1_000), true), (chapterTwo, true), (prose(3_000, about: "desert"), false)]), eager: true)
        await first.idle()
        XCTAssertEqual(first.cards.count, 3)

        // "Set my place here", 1,000 characters into chapter two. Nothing runs (the phone
        // is saving power), so this shows exactly what the saved recaps allow.
        let moved = makeWorker(Script(), quietly: false)
        moved.refresh(source(key, [(prose(1_000), true), (String(chapterTwo.prefix(1_000)), false)]), eager: false)
        await moved.idle()
        XCTAssertEqual(moved.cards.map(\.index), [0, 1], "no card for the chapter that is now ahead")
        XCTAssertEqual(moved.cards[0].state, .ready)
        XCTAssertNil(moved.cards[1].summary, "the whole-chapter recap covers pages that are now ahead")
        XCTAssertEqual(moved.cards[1].state, .waiting)
    }

    @MainActor
    func testRedoReplacesARecap() async {
        let book = source(newBookKey(), [(prose(1_000), true)])
        let script = Script { _, _ in "First try." }
        let worker = makeWorker(script)
        worker.refresh(book, eager: true)
        await worker.idle()
        XCTAssertEqual(worker.cards[0].summary, "First try.")

        script.answer { _, _ in "Second try." }
        worker.redo(0)
        XCTAssertNil(worker.cards[0].summary)
        await worker.idle()
        XCTAssertEqual(worker.cards[0].summary, "Second try.")
    }

    @MainActor
    func testRedoAsksTheModelThatVaries() async {
        let book = source(newBookKey(), [(prose(1_000), true)])
        let same = Script { _, _ in "The same every time." }
        let varied = Script { _, _ in "A different telling." }
        let worker = makeWorker(same, vary: varied)
        worker.refresh(book, eager: true)
        await worker.idle()
        XCTAssertEqual(worker.cards[0].summary, "The same every time.")
        XCTAssertEqual(varied.calls.count, 0)

        worker.redo(0)
        await worker.idle()
        XCTAssertEqual(worker.cards[0].summary, "A different telling.")
        XCTAssertEqual(worker.cards[0].state, .ready)
    }
}
