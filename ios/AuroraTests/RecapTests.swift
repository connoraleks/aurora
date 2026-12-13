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
    /// Prompts that recap a piece of text (not merges).
    var recapPrompts: [String] { calls.filter { !Script.isMerge($0.instructions) }.map(\.prompt) }
    var mergeCount: Int { calls.filter { Script.isMerge($0.instructions) }.count }

    static func isMerge(_ instructions: String) -> Bool { instructions.contains("Merge") }
}

/// Pieces handed back as they are made.
private final class PieceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var saved: [String: RecapCache.Piece] = [:]
    func put(_ key: String, _ piece: RecapCache.Piece) { lock.withLock { saved[key] = piece } }
    var pieces: [String: RecapCache.Piece] { lock.withLock { saved } }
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
        XCTAssertEqual(script.mergeCount, 1)
        XCTAssertEqual(Set(box.pieces.keys), Set(first.pieceKeys))

        let again = try await makeRecap(text, known: box.pieces, script)
        XCTAssertEqual(script.recapPrompts.count, 3, "no piece was recapped twice")
        XCTAssertEqual(script.mergeCount, 2)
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

    func testWhenTheMergeIsDeclinedThePiecesStandAsTheyAre() async throws {
        let script = Script { instructions, prompt in
            if Script.isMerge(instructions) { throw RecapFailure.declined }
            return "Recap of \(prompt.count)."
        }
        let box = PieceBox()
        let recap = try await makeRecap(prose(15_000), script, box: box)
        XCTAssertEqual(script.mergeCount, 2, "asked twice, then gave up")
        let parts = recap.pieceKeys.compactMap { box.pieces[$0]?.summary }
        XCTAssertEqual(recap.summary, parts.joined(separator: " "))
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

final class RecapPlanTests: XCTestCase {
    private func entry(_ length: Int) -> RecapCache.Entry { .init(title: "T", summary: "S", length: length) }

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
    private func makeWorker(_ script: Script, quietly: Bool = true) -> RecapWorker {
        RecapWorker(generate: script.generate, mayWorkQuietly: { quietly }, quietPause: .zero, busyPause: .zero)
    }

    @MainActor
    func testRecapsEveryChapterReadNewestFirstAndKeepsThemForNextTime() async {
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
                       ["desert", "mountain", "harbour"])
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
        let book = source(key, [(prose(1_000), true), ("The GORE chapter. " + prose(900), true)])
        let script = Script { _, prompt in
            if prompt.contains("GORE") { throw RecapFailure.declined }
            return "Recap of \(prompt.count)."
        }
        let worker = makeWorker(script)
        worker.refresh(book, eager: true)
        await worker.idle()
        XCTAssertEqual(worker.cards.map(\.state), [.ready, .failed(.declined)])
        XCTAssertEqual(script.recapPrompts.filter { $0.contains("GORE") }.count, 1)

        // Opening the sheet again tries again, up to three times in all, then waits.
        for _ in 0 ..< 4 {
            worker.refresh(book, eager: true)
            await worker.idle()
        }
        XCTAssertEqual(script.recapPrompts.filter { $0.contains("GORE") }.count, RecapPlan.maxAttempts)
        XCTAssertEqual(worker.cards[1].state, .failed(.declined))
        XCTAssertEqual(RecapCache.load(bookKey: key).failures?[1]?.attempts, RecapPlan.maxAttempts)

        // "Try again" on the card.
        script.answer { _, prompt in "Recap of \(prompt.count)." }
        worker.redo(1)
        await worker.idle()
        XCTAssertEqual(worker.cards.map(\.state), [.ready, .ready])
        XCTAssertNil(RecapCache.load(bookKey: key).failures?[1])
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
}
