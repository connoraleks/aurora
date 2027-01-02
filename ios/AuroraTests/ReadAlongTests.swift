@testable import Aurora
import ReaderKit
import XCTest

/// Keeping the pages with the narration: which page moves, when, and when it's left alone.
@MainActor
final class ReadAlongTests: XCTestCase {
    /// A book of 100-character pages: chapter 0 has 1,000 characters, chapter 1 has 2,000.
    private final class Pages: NarrationPages {
        static let lengths = [1000, 2000]
        weak var readAlong: ReadAlong?
        var page = 0
        var canMoveForNarration = true
        var turns = 0
        var jumps = 0
        var mark: Position?
        var marksWord = false
        var marksLine = false

        private func pageNumber(_ p: Position) -> Int { (p.index == 0 ? p.offset : 1000 + p.offset) / 100 }
        /// How far down the page the reader's saved place is.
        var placeOnPage = 0
        private func place(_ character: Int) -> Position {
            character < 1000 ? Position(index: 0, offset: character) : Position(index: 1, offset: character - 1000)
        }
        var pageStart: Position? { place(page * 100) }
        var currentPosition: Position? { place(page * 100 + placeOnPage) }
        func narrationDistance(to position: Position) -> NarrationDistance {
            let away = pageNumber(position) - page
            return away == 0 ? .onScreen : abs(away) <= 3 ? .turns(away) : .far
        }
        func turnForNarration(forward: Bool) { page += forward ? 1 : -1; turns += 1 }
        func goForNarration(to position: Position) { page = pageNumber(position); jumps += 1 }
        func markNarration(at position: Position?, showsWord: Bool, showsLine: Bool) {
            mark = position
            marksWord = showsWord
            marksLine = showsLine
        }
        func readerGoes(to page: Int) {
            self.page = page
            readAlong?.readerMoved()
        }
    }

    private final class Ear: NarrationEar {
        var onEvent: ((NarrationEarEvent) -> Void)?
        var isOn = false
        /// Nil when it gives no sound.
        var sound: [VoiceFrame]?
        var soundDelay: TimeInterval = 0
        func newSound() -> [VoiceFrame]? {
            defer { sound = sound.map { _ in [] } }
            return sound
        }
        func start() { isOn = true }
        func stop() { isOn = false }
    }

    private var time = Date(timeIntervalSinceReferenceDate: 5000)
    private var isPlaying = true
    private var pages: Pages!
    private var ear: Ear!
    private var defaults: UserDefaults!
    private var words: [String] = []

    override func setUp() async throws {
        let suite = "read-along-tests"
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        pages = Pages()
        ear = Ear()
        isPlaying = true
        // 500 different words of five letters and a space: 3,000 characters, 20 words a page
        // (near enough: 100 / 6).
        let letters = Array("abcdefghij").map(String.init)
        words = (0 ..< 500).map { n in ["w", letters[n / 100], letters[(n / 10) % 10], letters[n % 10], "x"].joined() }
    }

    /// The narration takes 300 seconds: 10 characters a second.
    private func make(_ version: ReadAlong.Version, audioSeconds: Int? = 300) -> ReadAlong {
        let readAlong = ReadAlong(canListen: true, defaults: defaults, ticksItself: false, now: { [unowned self] in time })
        let words = words
        let ear = ear!
        readAlong.book = ReadAlong.Book(
            key: "book",
            progress: { BookProgress(chapterLengths: Pages.lengths) },
            words: {
                let text = words.joined(separator: " ") + " "
                let units = text as NSString
                return BookWords(chapters: [
                    (index: 0, words: SpokenText.words(in: units.substring(to: 1000))),
                    (index: 1, words: SpokenText.words(in: units.substring(from: 1000))),
                ])
            },
            times: { ([], audioSeconds) },
            makeEar: { ear }
        )
        readAlong.isAudioPlaying = { [unowned self] in isPlaying }
        readAlong.pages = pages
        pages.readAlong = readAlong
        readAlong.choose(version)
        return readAlong
    }

    /// Lets the loading tasks finish.
    private func settle() async {
        for _ in 0 ..< 20 { await Task.yield() }
        try? await Task.sleep(nanoseconds: 20_000_000)
    }

    private func pass(_ seconds: Double, _ readAlong: ReadAlong) {
        for _ in 0 ..< Int(seconds * 4) {
            time += 0.25
            readAlong.tick()
        }
    }

    // MARK: Follow along

    func testFollowsFromTheTappedLine() async {
        let along = make(.follow)
        along.start()
        XCTAssertEqual(along.phase, .needsLine)
        XCTAssertTrue(along.takesLineTaps)
        await settle()
        XCTAssertEqual(along.timing, .length)
        pass(30, along)
        XCTAssertEqual(pages.page, 0, "nothing moves before a line is tapped")
        XCTAssertTrue(along.tapped(line: Position(index: 0, offset: 50)))
        XCTAssertEqual(along.phase, .running)
        pass(4.5, along)
        XCTAssertEqual(pages.page, 0)
        XCTAssertNotNil(pages.mark)
        pass(1, along)
        XCTAssertEqual(pages.page, 1)
        // Into the next chapter, one turn at a time.
        pass(100, along)
        XCTAssertEqual(pages.page, 11)
        XCTAssertEqual(pages.jumps, 0)
        XCTAssertEqual(pages.mark?.index, 1)
        // Twice the speed.
        along.setSpeed(2)
        pass(20, along)
        XCTAssertEqual(pages.page, 15)
        // The end of the book ends it.
        pass(200, along)
        XCTAssertEqual(along.phase, .off)
        XCTAssertNil(pages.mark)
    }

    func testALineTappedBeforeTheTimesLoadStillCounts() async {
        let along = make(.follow)
        along.start()
        XCTAssertTrue(along.tapped(line: Position(index: 0, offset: 0)))
        time += 15
        await settle()
        along.tick()
        XCTAssertEqual(pages.page, 1)
    }

    func testPausesAndCarriesOnWithTheAudiobook() async {
        let along = make(.follow)
        along.start()
        await settle()
        _ = along.tapped(line: Position(index: 0, offset: 0))
        pass(5, along)
        isPlaying = false
        pass(60, along)
        XCTAssertEqual(along.phase, .paused)
        XCTAssertFalse(along.isWithAudiobook)
        XCTAssertEqual(pages.page, 0)
        isPlaying = true
        pass(4, along)
        XCTAssertEqual(along.phase, .running)
        XCTAssertEqual(pages.page, 0)
        pass(3, along)
        XCTAssertEqual(pages.page, 1)
        // A pause asked for here isn't undone by the audiobook still playing.
        along.pause()
        pass(60, along)
        XCTAssertEqual(along.phase, .paused)
        XCTAssertEqual(pages.page, 1)
        along.resume()
        XCTAssertEqual(along.phase, .running)
    }

    /// The line is tapped while Audible is paused: it waits there until it plays.
    func testALineTappedWhilePausedWaits() async {
        let along = make(.follow)
        along.start()
        await settle()
        _ = along.tapped(line: Position(index: 0, offset: 0))
        pass(3, along)
        isPlaying = false
        pass(5, along)
        _ = along.tapped(line: Position(index: 0, offset: 90))
        XCTAssertEqual(along.phase, .paused)
        pass(60, along)
        XCTAssertEqual(pages.page, 0)
        isPlaying = true
        pass(3, along)
        XCTAssertEqual(pages.page, 1)
    }

    // MARK: The reader's own turns

    func testTheReadersOwnTurnsAreLeftAlone() async {
        let along = make(.follow)
        along.start()
        await settle()
        _ = along.tapped(line: Position(index: 0, offset: 0))
        pages.readerGoes(to: 2)
        XCTAssertTrue(along.isLookingAway)
        pass(12, along)
        XCTAssertEqual(pages.page, 2, "the narration is on page 1; the reader is ahead")
        // It gets there: reading along again, and on to the next page.
        pass(9, along)
        XCTAssertFalse(along.isLookingAway)
        pass(10, along)
        XCTAssertEqual(pages.page, 3)
        // Away, and back by asking.
        pages.readerGoes(to: 25)
        pass(5, along)
        XCTAssertEqual(pages.page, 25)
        along.backToNarration()
        XCTAssertEqual(pages.page, 3)
        XCTAssertFalse(along.isLookingAway)
        // Away, and back by tapping a line there.
        pages.readerGoes(to: 20)
        _ = along.tapped(line: Position(index: 1, offset: 1010))
        XCTAssertFalse(along.isLookingAway)
        pass(10, along)
        XCTAssertEqual(pages.page, 21)
    }

    func testNothingMovesWhileThePagesAreBusyOrTheBookIsClosed() async {
        let along = make(.follow)
        along.start()
        await settle()
        _ = along.tapped(line: Position(index: 0, offset: 0))
        pages.canMoveForNarration = false
        pass(60, along)
        XCTAssertEqual(pages.page, 0)
        pages.canMoveForNarration = true
        along.isBookClosed = { true }
        pass(1, along)
        XCTAssertEqual(pages.page, 0)
        along.isBookClosed = { false }
        // Further on than a few turns by now: it goes straight there.
        along.tick()
        XCTAssertEqual(pages.page, 6)
        XCTAssertEqual(pages.jumps, 1)
    }

    // MARK: Listening

    private func say(_ range: Range<Int>) {
        for n in range { ear.onEvent?(.heard(words[n], isFinal: true)) }
    }

    func testListeningFindsThePlaceAndTurnsThePage() async {
        let along = make(.listen)
        along.start()
        XCTAssertEqual(along.phase, .starting)
        XCTAssertFalse(along.takesLineTaps)
        XCTAssertFalse(along.tapped(line: Position(index: 0, offset: 0)))
        await settle()
        ear.onEvent?(.started)
        XCTAssertEqual(along.phase, .finding)
        XCTAssertFalse(along.hasHeardWords)
        XCTAssertFalse(along.isWithAudiobook, "nothing heard yet")
        // Word 200 is at character 1,200: page 12.
        say(200 ..< 212)
        XCTAssertEqual(along.phase, .running)
        XCTAssertTrue(along.isWithAudiobook)
        XCTAssertEqual(pages.page, 12)
        XCTAssertEqual(pages.jumps, 1)
        say(212 ..< 220)
        XCTAssertEqual(pages.page, 13)
        XCTAssertEqual(pages.turns, 1)
        XCTAssertEqual(pages.mark?.index, 1)
    }

    /// What counts as listened to in the reading log: the page following the narrator, not
    /// Listening being switched on.
    func testOnlyAPageThatFollowsTheNarratorCountsAsListening() async {
        let along = make(.listen)
        along.start()
        await settle()
        ear.onEvent?(.started)
        say(200 ..< 212)
        XCTAssertTrue(along.isWithAudiobook)
        // The audiobook goes quiet, and Listening stays on.
        pass(40, along)
        XCTAssertEqual(along.phase, .running)
        XCTAssertFalse(along.isWithAudiobook, "nothing was heard for a while")
        XCTAssertFalse(along.hearsBook)
        say(212 ..< 220)
        XCTAssertTrue(along.isWithAudiobook)
        // Turned a moment early, and then read on alone.
        pages.readerGoes(to: pages.page + 1)
        XCTAssertTrue(along.isWithAudiobook)
        pages.readerGoes(to: 30)
        XCTAssertFalse(along.isWithAudiobook, "reading elsewhere by eye")
        XCTAssertTrue(along.hearsBook, "the narrator is still heard")
        along.backToNarration()
        XCTAssertTrue(along.isWithAudiobook)
    }

    func testAStretchIsWhatMostOfItWas() {
        var stretch = ReadStretch()
        // Opening the book isn't reading.
        stretch.moved(to: 20, from: 20, isFollowing: true)
        XCTAssertFalse(stretch.isListened)
        stretch.moved(to: 20.7, from: 20, isFollowing: true)
        stretch.moved(to: 21, from: 20, isFollowing: false)
        let sent = stretch.taken()
        XCTAssertTrue(sent.isListened)
        // The next one starts afresh, and a failed send goes with it.
        stretch.moved(to: 21.2, from: 21, isFollowing: false)
        XCTAssertFalse(stretch.isListened)
        stretch.add(sent)
        XCTAssertTrue(stretch.isListened)
        // Going over old ground adds nothing.
        var again = ReadStretch()
        again.moved(to: 5, from: 50, isFollowing: true)
        again.moved(to: 9, from: 50, isFollowing: true)
        XCTAssertFalse(again.isListened)
    }

    /// Once Listening follows the narrator the page is only the page: the headphones among the
    /// reader's controls are the way back to its panel.
    func testNothingSitsOnThePageWhileListeningFollows() async {
        let along = make(.listen)
        XCTAssertFalse(along.hasPill)
        along.start()
        XCTAssertTrue(along.hasPill, "getting ready")
        await settle()
        ear.onEvent?(.started)
        XCTAssertTrue(along.hasPill, "finding the place")
        say(200 ..< 212)
        XCTAssertEqual(along.phase, .running)
        XCTAssertFalse(along.hasPill)
        pages.readerGoes(to: 30)
        XCTAssertTrue(along.hasPill, "the way back to the narration")
        along.backToNarration()
        XCTAssertFalse(along.hasPill)
    }

    /// Following by the clock, and at a set pace, there's a pause on the page.
    func testThePauseStaysOnThePageWithoutListening() async {
        let along = make(.follow)
        along.start()
        await settle()
        _ = along.tapped(line: Position(index: 0, offset: 0))
        XCTAssertEqual(along.phase, .running)
        XCTAssertTrue(along.hasPill)
    }

    /// Between one piece of news and the next the word moves on, then waits.
    func testTheWordMovesOnWhileListening() async throws {
        let along = make(.listen)
        along.start()
        await settle()
        ear.onEvent?(.started)
        say(200 ..< 212)
        XCTAssertTrue(pages.marksWord)
        // The last word heard, six characters a word.
        let heard = 211 * 6 - 1000
        pass(1, along)
        XCTAssertGreaterThan(try XCTUnwrap(pages.mark).offset, heard)
        pass(10, along)
        XCTAssertLessThanOrEqual(try XCTUnwrap(pages.mark).offset, heard + 5 * 6)
        along.setHighlightsWord(false)
        XCTAssertFalse(pages.marksWord)
        XCTAssertNotNil(pages.mark, "the line stays marked")
        XCTAssertFalse(pages.marksLine, "the whole line only when asked")
        along.setHighlightsLine(true)
        XCTAssertTrue(pages.marksLine)
        let again = ReadAlong(canListen: true, defaults: defaults, ticksItself: false)
        XCTAssertFalse(again.highlightsWord)
        XCTAssertTrue(again.highlightsLine)
    }

    /// The ear says when each word was said: the word marked is the one heard now, however
    /// late the news, and it holds while the narrator is silent.
    func testTheWordGoesByWhenItWasSaid() async throws {
        let along = make(.listen)
        along.start()
        await settle()
        ear.onEvent?(.started)
        // A voice that never varies: only the news says where it is.
        func hum(_ seconds: Double, quietly: Bool = false) {
            let frame = VoiceFrame(levels: SIMD8(repeating: quietly ? -4.5 : 0), floor: SIMD8(repeating: -4.5))
            ear.sound = (ear.sound ?? []) + Array(repeating: frame, count: Int((seconds * 100).rounded()))
        }
        // Five words a second, each heard of a second later and dated the way speech-to-text
        // does it, a little past its end.
        hum(1)
        func read(_ range: Range<Int>) {
            for n in range {
                hum(0.2)
                ear.onEvent?(.heard(words[200 + n], isFinal: true, spokenAt: Double(n + 1) / 5 + 0.3))
                time += 0.2
                along.tick()
            }
        }
        read(0 ..< 60)
        func marked() throws -> Int { (try XCTUnwrap(pages.mark).offset + 1000) / 6 }
        XCTAssertEqual(try marked(), 265, accuracy: 1)
        hum(1, quietly: true)
        along.tick()
        let held = try marked()
        for _ in 0 ..< 20 {
            hum(1, quietly: true)
            pass(1, along)
        }
        XCTAssertEqual(try marked(), held)
        // Wireless headphones, and the reader's own setting: later by that much.
        along.setGlowDelay(0.4)
        XCTAssertEqual(ReadAlong(canListen: true, defaults: defaults, ticksItself: false).glowDelay, 0.4)
        ear.soundDelay = 0.2
        along.stop()
        along.start()
        await settle()
        ear.onEvent?(.started)
        hum(1)
        read(0 ..< 40)
        XCTAssertEqual(try marked(), 242, accuracy: 1)
        along.setGlowDelay(9)
        XCTAssertEqual(along.glowDelay, 1)
    }

    /// Listening for a moment is one way to set the line for follow-along.
    func testSwitchingToFollowAlongCarriesOnFromWhatWasHeard() async {
        let along = make(.listen)
        along.start()
        await settle()
        ear.onEvent?(.started)
        say(200 ..< 212)
        along.choose(.follow)
        XCTAssertFalse(ear.isOn)
        XCTAssertEqual(along.phase, .running)
        await settle()
        pass(10, along)
        XCTAssertEqual(pages.page, 13)
    }

    func testWhenSharingEnds() async {
        var active: [Bool] = []
        let along = make(.listen)
        along.onActiveChange = { active.append($0) }
        along.start()
        await settle()
        ear.onEvent?(.started)
        ear.onEvent?(.ended("Screen sharing ended."))
        XCTAssertEqual(along.phase, .stopped("Screen sharing ended."))
        XCTAssertFalse(along.isActive)
        XCTAssertEqual(active, [true, false])
        // Connor, 2026-12-26: one tap listens again, rather than offering Follow along.
        XCTAssertTrue(along.offersListening)
        along.start()
        XCTAssertTrue(ear.isOn)
        XCTAssertEqual(along.phase, .starting)
        // Called off in iOS's own sheet: no message.
        ear.onEvent?(.ended(nil))
        XCTAssertEqual(along.phase, .off)
        // A long time later, follow-along asks for the line again.
        time += 600
        along.followInstead()
        XCTAssertEqual(along.phase, .needsLine)
    }

    /// Trying again wouldn't help, so Follow along is offered.
    func testWhenListeningCannotWorkHere() async {
        let along = make(.listen)
        along.start()
        await settle()
        ear.onEvent?(.unavailable("This book looks to be in Russian, which Listening can't follow yet."))
        XCTAssertEqual(along.phase, .stopped("This book looks to be in Russian, which Listening can't follow yet."))
        XCTAssertFalse(along.offersListening)
        XCTAssertFalse(ear.isOn)
    }

    // MARK: The book's language

    private static let english = String(repeating: "He had come to the university to study the soil, and he stayed to read and to teach. ", count: 5)
    private static let spanish = String(repeating: "En un lugar de la Mancha vivía un hidalgo que pasaba las noches leyendo libros. ", count: 5)

    /// Connor, 2026-12-29: Stoner, in English, wouldn't listen, since its file says it is in Russian.
    func testTheTextSaysWhichLanguageToListenFor() {
        for tag in ["ru", nil, "", "und", "english", "x-default", "mul"] {
            XCTAssertEqual(ReadAlongBook.language(saying: tag, samples: [Self.english]), "en", tag ?? "nil")
        }
        XCTAssertEqual(ReadAlongBook.language(saying: "en", samples: [Self.spanish]), "es")
    }

    func testTheFileSaysWhichEnglish() {
        for tag in ["en-GB", "en_US", "eng"] {
            XCTAssertEqual(ReadAlongBook.language(saying: tag, samples: [Self.english]), tag)
        }
        // Too little text to tell.
        XCTAssertEqual(ReadAlongBook.language(saying: "fr", samples: ["Stoner"]), "fr")
    }

    /// Connor, 2026-12-30: does a character speaking French break it?
    func testAnotherLanguageInsideABookIsOutvoted() {
        let french = String(repeating: "Je vous dis que ce n'est pas possible, monsieur, il faut partir ce soir avec votre mère. ", count: 5)
        for tag in ["en-US", "ru", nil] {
            let expected = tag == "en-US" ? tag : "en"
            // Whole passages, and lines of it between the English.
            XCTAssertEqual(ReadAlongBook.language(saying: tag, samples: [french, Self.english, Self.english, french, Self.english]), expected)
            let mixed = Self.english + "“Je ne sais pas, monsieur,” he said. " + Self.english
            XCTAssertEqual(ReadAlongBook.language(saying: tag, samples: [mixed]), expected)
        }
        // Half and half (an edition with both): the file knows best.
        XCTAssertEqual(ReadAlongBook.language(saying: "fr", samples: [french, Self.english]), "fr")
    }

    func testALanguageItCannotFollowIsNamed() {
        for tag in ["ru", "ru-RU", "rus"] {
            XCTAssertEqual(ReadAlongBook.cannotListen(in: tag), "This book looks to be in Russian, which Listening can't follow yet.")
        }
        for tag in [nil, "", "mul", "x-default", "english"] {
            XCTAssertEqual(ReadAlongBook.cannotListen(in: tag), "Listening can't tell which language this book is in.", tag ?? "nil")
        }
    }

    // MARK: Listening with the book closed

    /// Connor, 2026-12-26: going to see what a friend is up to ended Listening, and coming back
    /// meant starting it again.
    func testListeningGoesOnWithTheBookClosed() async {
        var places: [Position] = []
        let along = make(.listen)
        along.onNarratedWithoutPage = { places.append($0) }
        along.start()
        await settle()
        ear.onEvent?(.started)
        say(200 ..< 212)
        XCTAssertTrue(places.isEmpty)
        // They had wandered off in the book first.
        pages.readerGoes(to: 2)
        XCTAssertTrue(along.isLookingAway)

        XCTAssertTrue(along.pageClosed())
        let left = (pages.page, pages.turns, pages.jumps)
        say(212 ..< 300)
        XCTAssertTrue(ear.isOn)
        XCTAssertEqual(along.phase, .running)
        XCTAssertEqual(places.last?.index, 1)
        XCTAssertEqual(places.last?.offset ?? 0, 299 * 6 - 1000, accuracy: 12)
        XCTAssertEqual(along.narratedPlace, places.last)
        XCTAssertTrue(left == (pages.page, pages.turns, pages.jumps), "the old page is left alone")

        // Back in the book, on a page that opens at the narrator.
        let again = Pages()
        again.page = 17
        again.readAlong = along
        along.pages = again
        along.pageOpened()
        XCTAssertFalse(along.isLookingAway)
        let count = places.count
        say(300 ..< 306)
        XCTAssertEqual(places.count, count)
        XCTAssertEqual(again.page, 18)
        XCTAssertNotNil(again.mark)
        XCTAssertFalse(along.hasPill, "nothing to start again")
    }

    /// Nobody is looking at the page the other two move, and nothing is being heard yet while
    /// iOS is still asking.
    func testOnlyListeningThatIsOnOutlivesThePage() async {
        for version in [ReadAlong.Version.follow, .pace] {
            let along = make(version)
            along.start()
            await settle()
            _ = along.tapped(line: Position(index: 0, offset: 0))
            XCTAssertEqual(along.phase, .running)
            XCTAssertFalse(along.pageClosed())
            XCTAssertEqual(along.phase, .off)
        }
        let along = make(.listen)
        XCTAssertFalse(along.pageClosed(), "never started")
        along.start()
        XCTAssertEqual(along.phase, .starting)
        XCTAssertFalse(along.pageClosed())
        XCTAssertFalse(ear.isOn)
    }

    /// An audiobook that was put away mustn't leave the phone sharing for hours.
    func testListeningEndsWhenTheAudiobookIsGoneAndTheBookIsClosed() async {
        var active: [Bool] = []
        let along = make(.listen)
        along.onActiveChange = { active.append($0) }
        along.start()
        await settle()
        ear.onEvent?(.started)
        say(200 ..< 212)
        pass(ReadAlong.quietLimit + 60, along)
        XCTAssertTrue(along.isActive, "with the page open it waits as long as it takes")

        XCTAssertTrue(along.pageClosed())
        pass(ReadAlong.quietLimit - 60, along)
        XCTAssertTrue(along.isActive)
        say(212 ..< 216)
        pass(ReadAlong.quietLimit - 60, along)
        XCTAssertTrue(along.isActive, "heard again in between")
        pass(120, along)
        XCTAssertFalse(ear.isOn)
        XCTAssertEqual(along.phase, .stopped("Listening ended after 10 minutes without your audiobook."))
        XCTAssertEqual(active, [true, false])
    }

    private func startListening() async -> ReadAlong {
        let along = make(.listen)
        along.start()
        await settle()
        ear.onEvent?(.started)
        say(200 ..< 212)
        XCTAssertEqual(along.phase, .running)
        return along
    }

    /// Connor, 2026-12-28: the same wait in another app, or with the phone locked on the page.
    func testListeningEndsWhenTheAppIsLeftWithThePageOpen() async {
        let along = await startListening()
        pass(ReadAlong.quietLimit - 60, along)
        along.appIsAway(true)
        pass(ReadAlong.quietLimit - 60, along)
        XCTAssertTrue(along.isActive, "the wait starts when they leave")
        along.appIsAway(false)
        pass(ReadAlong.quietLimit + 60, along)
        XCTAssertTrue(along.isActive, "they're looking at the page")
        along.appIsAway(true)
        // Closed on the way out: still the same wait.
        pass(ReadAlong.quietLimit - 60, along)
        XCTAssertTrue(along.pageClosed())
        pass(120, along)
        XCTAssertEqual(along.phase, .stopped("Listening ended after 10 minutes without your audiobook."))
        XCTAssertFalse(ear.isOn)
    }

    /// A foreword the file leaves out is still the audiobook, but another book isn't.
    func testTalkThatIsNotInTheBookWaitsLonger() async {
        let along = await startListening()
        along.appIsAway(true)
        func talk(minutes: Int) {
            for _ in 0 ..< minutes {
                ear.onEvent?(.heard("nobody printed any of this", isFinal: true))
                pass(60, along)
            }
        }
        talk(minutes: 25)
        XCTAssertTrue(along.isActive)
        say(212 ..< 224)
        XCTAssertEqual(along.phase, .running)
        talk(minutes: 25)
        XCTAssertTrue(along.isActive, "the book was heard again in between")
        talk(minutes: 6)
        XCTAssertEqual(along.phase, .stopped("Listening ended after 30 minutes without hearing this book."))
    }

    /// Connor, 2026-12-28: a paused audiobook isn't reading.
    func testPausesAreMeasured() async {
        let along = await startListening()
        let start = time
        pass(20, along)
        say(212 ..< 216)
        XCTAssertEqual(along.paused(since: start, until: time, withCurrent: true), 0, "a breath between chapters")
        pass(300, along)
        XCTAssertEqual(along.paused(since: start, until: time), 0, "not over yet")
        XCTAssertEqual(along.paused(since: start, until: time, withCurrent: true), 300)
        say(216 ..< 220)
        pass(10, along)
        XCTAssertEqual(along.paused(since: start, until: time), 300)
        XCTAssertEqual(along.paused(since: start.addingTimeInterval(120), until: time), 200, "only the part after that")
        XCTAssertEqual(along.paused(since: time, until: time), 0)
        // Stopped while paused: the pause isn't forgotten with it.
        let before = time
        pass(120, along)
        along.stop()
        XCTAssertEqual(along.paused(since: before, until: time), 120)
    }

    func testTheWaitThatEndsListeningIsAPause() async {
        let along = await startListening()
        let start = time
        along.appIsAway(true)
        pass(ReadAlong.quietLimit + 1, along)
        XCTAssertFalse(along.isActive)
        XCTAssertEqual(along.paused(since: start, until: time), ReadAlong.quietLimit, accuracy: 1.5)
    }

    // MARK: My pace

    /// 240 words a minute here is 24 characters a second: a page takes about 4.2 seconds.
    private func startPacing(from page: Int = 0) async -> ReadAlong {
        let along = make(.pace)
        pages.page = page
        along.start()
        XCTAssertEqual(along.phase, .starting)
        await settle()
        XCTAssertEqual(along.phase, .running)
        return along
    }

    func testPacingStartsOnThePageAndTurnsIt() async {
        isPlaying = false
        let along = await startPacing(from: 3)
        XCTAssertFalse(ear.isOn)
        XCTAssertEqual(pages.mark?.offset ?? 0, 300, accuracy: 6)
        pass(1, along)
        XCTAssertEqual(pages.mark?.offset ?? 0, 300, accuracy: 6, "a moment to find the highlight")
        pass(3, along)
        XCTAssertFalse(along.isWithAudiobook, "My pace has no audiobook")
        XCTAssertEqual(pages.page, 3)
        pass(2, along)
        XCTAssertEqual(pages.page, 4)
        // Into the next chapter, one turn at a time, to the end of the book.
        pass(40, along)
        XCTAssertEqual(pages.mark?.index, 1)
        XCTAssertEqual(pages.jumps, 0)
        pass(120, along)
        XCTAssertEqual(pages.page, 29)
        XCTAssertEqual(along.phase, .off)
        XCTAssertNil(pages.mark)
        XCTAssertTrue(along.training.recent.isEmpty, "under two minutes of reading says little")
    }

    /// The saved place can be anywhere on the page (after folding, or a new text size), and it's
    /// the book's end on the last page: reading still starts at the top.
    func testPacingStartsAtTheTopOfThePageNotTheSavedPlace() async {
        pages.placeOnPage = 60
        let along = await startPacing(from: 3)
        XCTAssertEqual(pages.mark?.offset ?? 0, 300, accuracy: 6)
        pages.readerGoes(to: 7)
        XCTAssertEqual(pages.mark?.offset ?? 0, 700, accuracy: 6)
        along.stop()
    }

    /// At a high speed one tick covers several words, some of them on the next page.
    func testPacingNeverStepsOverTheTopOfAPage() async {
        defaults.set(600, forKey: "readAlong.wordsPerMinute")
        let along = await startPacing()
        for page in 1 ... 12 {
            while pages.page < page {
                time += 0.5
                along.tick()
            }
            along.tick()
            let place = pages.mark.map { $0.index * 1000 + $0.offset } ?? 0
            XCTAssertEqual(place, page * 100, accuracy: 6, "page \(page)")
        }
        along.stop()
    }

    /// Whatever holds the page holds the pacer: nothing is read behind a menu or a closed cover.
    func testPacingWaitsWhileThePageIsntInView() async throws {
        let along = await startPacing()
        pass(3, along)
        let held = try XCTUnwrap(pages.mark)
        pages.canMoveForNarration = false
        pass(60, along)
        pages.canMoveForNarration = true
        along.isBookClosed = { true }
        pass(60, along)
        along.isBookClosed = { false }
        // The app was away for an hour.
        time += 3600 / 4
        along.tick()
        XCTAssertEqual(try XCTUnwrap(pages.mark).offset, held.offset, accuracy: 24)
        XCTAssertEqual(pages.page, 0)
    }

    func testPacingGoesWhereTheReaderGoes() async throws {
        let along = await startPacing()
        pages.readerGoes(to: 7)
        XCTAssertFalse(along.isLookingAway)
        XCTAssertEqual(try XCTUnwrap(pages.mark).offset, 700, accuracy: 6)
        pass(6.5, along)
        XCTAssertEqual(pages.page, 8)
        // A line tapped.
        XCTAssertTrue(along.tapped(line: Position(index: 0, offset: 850)))
        XCTAssertEqual(try XCTUnwrap(pages.mark).offset, 850, accuracy: 6)
        // Paused, a turned page stays paused.
        along.pause()
        pages.readerGoes(to: 2)
        XCTAssertEqual(along.phase, .paused)
        pass(30, along)
        XCTAssertEqual(pages.page, 2)
        XCTAssertEqual(try XCTUnwrap(pages.mark).offset, 200, accuracy: 6)
        along.resume()
        pass(6, along)
        XCTAssertEqual(pages.page, 3)
    }

    func testALineTappedBeforeTheWordsAreReadyIsWhereItStarts() async throws {
        let along = make(.pace)
        along.start()
        XCTAssertTrue(along.tapped(line: Position(index: 0, offset: 60)))
        XCTAssertEqual(along.phase, .starting)
        await settle()
        XCTAssertEqual(try XCTUnwrap(pages.mark).offset, 60, accuracy: 6)
    }

    /// Pages that turn by themselves log themselves too: not to someone who fell asleep.
    func testPacingAsksAfterALongTimeUntouched() async {
        let along = await startPacing()
        along.choosePace(100)
        XCTAssertTrue(along.keepsScreenOn)
        // Reading slowly for a while, with a touch now and then.
        time += 15 * 60
        along.choosePace(110)
        time += 15 * 60
        along.tick()
        XCTAssertFalse(along.asksStillReading)
        time += 6 * 60
        along.tick()
        XCTAssertTrue(along.asksStillReading)
        XCTAssertEqual(along.phase, .paused)
        XCTAssertFalse(along.keepsScreenOn)
        along.resume()
        XCTAssertFalse(along.asksStillReading)
        XCTAssertTrue(along.keepsScreenOn)
        pass(2, along)
        XCTAssertEqual(along.phase, .running)
    }

    func testPacingSpeedsUpWhenAskedAndRemembersItAll() async {
        let along = await startPacing()
        along.choosePace(250)
        along.setSpeedsUp(true)
        // The same page over and over for five minutes.
        for _ in 0 ..< 120 {
            pass(3, along)
            _ = along.tapped(line: Position(index: 0, offset: 0))
        }
        XCTAssertEqual(along.wordsPerMinute, 260)
        along.stop()
        XCTAssertEqual(along.training.recent.count, 1)
        let again = ReadAlong(canListen: false, defaults: defaults, ticksItself: false)
        XCTAssertEqual(again.version, .pace, "it needs no listening")
        XCTAssertEqual(again.versions, [.follow, .pace])
        XCTAssertEqual(again.wordsPerMinute, 260)
        XCTAssertTrue(again.training.speedsUp)
        XCTAssertEqual(again.training.recent, along.training.recent)
    }

    /// The reader's place says nothing about where a narrator is.
    func testFollowAlongAfterPacingAsksForTheLine() async {
        let along = await startPacing()
        pass(3, along)
        along.choose(.follow)
        XCTAssertEqual(along.phase, .needsLine)
    }

    // MARK: Remembered

    func testVersionSpeedAndLearnedPaceAreKept() async {
        let along = make(.follow, audioSeconds: nil)
        along.setSpeed(1.5)
        along.start()
        await settle()
        XCTAssertEqual(along.timing, .estimate)
        _ = along.tapped(line: Position(index: 0, offset: 0))
        time += 60
        _ = along.tapped(line: Position(index: 1, offset: 0))
        along.stop()
        let again = ReadAlong(canListen: true, defaults: defaults, ticksItself: false)
        XCTAssertEqual(again.version, .follow)
        XCTAssertEqual(again.speed, 1.5)
        XCTAssertNotNil(defaults.data(forKey: "readAlong.pace.book"))
        // Where listening isn't possible it's never offered.
        defaults.set("listen", forKey: "readAlong.version")
        let old = ReadAlong(canListen: false, defaults: defaults, ticksItself: false)
        XCTAssertEqual(old.version, .follow)
        old.choose(.listen)
        XCTAssertEqual(old.version, .follow)
    }

    func testCharactersToPlaces() {
        let progress = BookProgress(chapterLengths: [0, 100, 0, 50])
        XCTAssertEqual(progress.position(atCharacter: 0), Position(index: 1, offset: 0))
        XCTAssertEqual(progress.position(atCharacter: 99), Position(index: 1, offset: 99))
        XCTAssertEqual(progress.position(atCharacter: 100), Position(index: 3, offset: 0))
        XCTAssertEqual(progress.position(atCharacter: 900), Position(index: 3, offset: 50))
    }

    // MARK: Switched off

    func testSwitchingListeningOffEndsItAndFollowAlongCarriesOn() async {
        let readAlong = make(.listen)
        readAlong.start()
        ear.onEvent?(.started)
        await settle()
        XCTAssertTrue(ear.isOn)

        readAlong.setCanListen(false)
        XCTAssertFalse(ear.isOn)
        XCTAssertFalse(readAlong.isActive)
        XCTAssertEqual(readAlong.version, .follow)
        guard case .stopped = readAlong.phase else { return XCTFail("\(readAlong.phase)") }
        XCTAssertFalse(readAlong.offersListening)

        readAlong.choose(.listen)
        XCTAssertEqual(readAlong.version, .follow)
        readAlong.followInstead()
        XCTAssertTrue(readAlong.isActive)
        XCTAssertFalse(ear.isOn)

        // Back on: their own choice returns, but not under a Follow along that's running.
        readAlong.setCanListen(true)
        XCTAssertEqual(readAlong.version, .follow)
        readAlong.stop()
    }

    func testListeningComesBackWhenItsSwitchedOnAgain() {
        let readAlong = make(.listen)
        readAlong.setCanListen(false)
        XCTAssertEqual(readAlong.phase, .off)
        XCTAssertEqual(readAlong.version, .follow)
        readAlong.setCanListen(true)
        XCTAssertEqual(readAlong.version, .listen)
    }

    func testSharingIsExplainedOnce() {
        let readAlong = make(.listen)
        XCTAssertFalse(readAlong.knowsAboutSharing)
        readAlong.sharingExplained()
        XCTAssertTrue(readAlong.knowsAboutSharing)
        XCTAssertTrue(ReadAlong(canListen: true, defaults: defaults, ticksItself: false).knowsAboutSharing)
    }
}
