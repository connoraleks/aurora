@testable import Aurora
import XCTest

/// Reading along with an audiobook playing in another app: finding the narration in the
/// text, staying with it, and counting along when nothing is heard.
final class NarrationTests: XCTestCase {
    // MARK: Words

    func testWordsAreFoldedTheWaySpeechHearsThem() {
        let text = "\u{201C}Don\u{2019}t,\u{201D} said Zo\u{EB}; the WELL-known caf\u{E9}'s 21 cats 🌊 ran."
        let words = SpokenText.words(in: text)
        XCTAssertEqual(words.map(\.key), ["dont", "said", "zoe", "the", "well", "known", "cafes", "twenty", "one", "cats", "ran"])
        // Offsets are UTF-16 in the original, like every position in the reader.
        let ran = (text as NSString).range(of: "ran")
        XCTAssertEqual(words.last, SpokenWord(key: "ran", offset: ran.location, length: 3))
        XCTAssertEqual(words[7].offset, words[8].offset)
    }

    func testYearsAndBigNumbers() {
        XCTAssertEqual(SpokenText.words(in: "In 1984, 1905 and 2500").map(\.key),
                       ["in", "nineteen", "eighty", "four", "nineteen", "oh", "five", "and", "2500"])
    }

    /// Canonical text runs paragraphs together, and holds footnotes no page shows.
    func testParagraphsNeverRunTogether() {
        let text = "Chapter OneIt was late.hidden noteBut"
        let words = SpokenText.words(in: text, paragraphs: [
            NSRange(location: 0, length: 11), NSRange(location: 11, length: 12), NSRange(location: 34, length: 3),
        ])
        XCTAssertEqual(words.map(\.key), ["chapter", "one", "it", "was", "late", "but"])
        XCTAssertEqual(words.last?.offset, 34)
        XCTAssertEqual(SpokenText.words(in: "abc", paragraphs: [NSRange(location: 1, length: 99)]).map(\.key), ["bc"])
    }

    func testTheWordAtAPlace() {
        let text = "\u{201C}Don\u{2019}t go,\u{201D} the well-known 1984 * * end" as NSString
        func word(at index: Int) -> String? { SpokenText.wordRange(in: text, at: index).map(text.substring(with:)) }
        XCTAssertEqual(word(at: 0), "Don\u{2019}t")
        XCTAssertEqual(word(at: 4), "Don\u{2019}t")
        XCTAssertEqual(word(at: 5), "Don\u{2019}t")
        XCTAssertEqual(word(at: 6), "go")
        XCTAssertEqual(word(at: text.range(of: "ll-").location), "well")
        XCTAssertEqual(word(at: text.range(of: "-").location), "known")
        XCTAssertEqual(word(at: text.range(of: "84").location), "1984")
        XCTAssertEqual(word(at: text.range(of: "*").location), "end")
        XCTAssertEqual(word(at: text.length - 1), "end")
        XCTAssertNil(word(at: text.length))
        XCTAssertNil(word(at: text.length + 60))
        XCTAssertNil(word(at: -1))
    }

    // MARK: The word being spoken

    /// News in bursts and up to a second and a half late, but dated: the letter shown stays
    /// with the voice at any speed, and never steps back.
    func testTheGlideStaysWithTheVoice() throws {
        for pace in [10.0, 14.6, 25, 45] {
            var glide = NarrationGlide()
            var last = 0.0
            for tenth in 0 ..< 400 {
                let time = Double(tenth) / 10
                let lateness = 0.4 + Double((tenth / 7) % 5) * 0.25
                if tenth % 7 == 0, time > 2 { glide.hear(letter: Int((time - lateness) * pace), at: time - lateness) }
                guard let letter = glide.letter(at: time, patience: 4) else { continue }
                XCTAssertGreaterThanOrEqual(letter, last)
                last = letter
                if time > 6 { XCTAssertEqual(letter, time * pace, accuracy: 0.2 * pace, "at \(time) s, pace \(pace)") }
            }
            XCTAssertEqual(glide.rate, pace, accuracy: pace * 0.06)
        }
    }

    /// Speech-to-text sends a second's words one after another, all with the same time.
    func testTheGlideKeepsPaceWhenWordsComeInBursts() throws {
        for pace in [14.0, 24] {
            var glide = NarrationGlide()
            for tenth in 0 ..< 300 {
                let time = Double(tenth) / 10
                if tenth % 10 == 0, time > 2 {
                    for word in (0 ..< 4).reversed() { glide.hear(letter: Int(time * pace) - word * 5, at: time) }
                    XCTAssertEqual(glide.rate, time > 5 ? pace : 14.6, accuracy: time > 5 ? 0.6 : 10)
                }
                guard let letter = glide.letter(at: time, patience: 4), time > 6 else { continue }
                XCTAssertEqual(letter, time * pace, accuracy: 0.1 * pace, "at \(time) s, pace \(pace)")
            }
        }
    }

    /// The narrator changes voice and speeds up: it's with them again in a few seconds.
    func testTheGlideKeepsUpWithAFasterVoice() throws {
        func spoken(_ time: Double) -> Double { time < 15 ? time * 13 : 195 + (time - 15) * 22 }
        var glide = NarrationGlide()
        for tenth in 0 ..< 300 {
            let time = Double(tenth) / 10
            if tenth % 5 == 0, time > 2 { glide.hear(letter: Int(spoken(time - 0.8)), at: time - 0.8) }
            guard let letter = glide.letter(at: time, patience: 4), time > 6 else { continue }
            XCTAssertEqual(letter, spoken(time), accuracy: time > 15 && time < 18.5 ? 11 : 5, "at \(time) s")
        }
    }

    func testTheGlideWaitsAndFollowsSkips() throws {
        var glide = NarrationGlide()
        XCTAssertNil(glide.letter(at: 0, patience: 4))
        glide.hear(letter: 500, at: 10)
        XCTAssertEqual(try XCTUnwrap(glide.letter(at: 10, patience: 4)), 500, accuracy: 0.01)
        // The clock stands still: so does it.
        for _ in 0 ..< 50 { XCTAssertEqual(try XCTUnwrap(glide.letter(at: 10, patience: 4)), 500, accuracy: 0.01) }
        // Nothing more is heard: on for as long as asked, and no further.
        for tenth in 0 ..< 200 { _ = glide.letter(at: 10 + Double(tenth) / 10, patience: 2) }
        XCTAssertEqual(try XCTUnwrap(glide.letter(at: 30, patience: 2)), 500 + 2 * 14.6, accuracy: 8)
        // Words settled late aren't a step back; a skip is.
        glide.hear(letter: 420, at: 8)
        XCTAssertGreaterThan(try XCTUnwrap(glide.letter(at: 30, patience: 2)), 500)
        glide.hear(letter: 100, at: 31)
        XCTAssertEqual(try XCTUnwrap(glide.letter(at: 31, patience: 2)), 100, accuracy: 0.01)
        glide.hear(letter: 5000, at: 32)
        XCTAssertEqual(try XCTUnwrap(glide.letter(at: 32, patience: 2)), 5000, accuracy: 0.01)
    }

    func testTheVoiceClockStopsForPauses() {
        var clock = VoiceClock()
        func play(_ seconds: Double, _ loudness: Float) {
            for _ in 0 ..< Int((seconds * 50).rounded()) { clock.add(seconds: 0.02, loudness: loudness) }
        }
        play(1, 0)
        XCTAssertEqual(clock.voiced, 0)
        // Words with short gaps between them, one much quieter.
        for word in 0 ..< 10 {
            play(0.3, word == 5 ? 0.008 : 0.1)
            play(0.1, 0.0005)
        }
        XCTAssertEqual(clock.voiced, 4, accuracy: 0.05)
        play(60, 0.0005)
        XCTAssertEqual(clock.voiced, 4.1, accuracy: 0.1)
        play(2, 0.1)
        XCTAssertEqual(clock.voiced, 6.1, accuracy: 0.1)
        // Halfway through those last two seconds, and in the pause before them.
        XCTAssertEqual(clock.voiced(atSound: 66), 5.1, accuracy: 0.1)
        XCTAssertEqual(clock.voiced(atSound: 50), 4.1, accuracy: 0.1)
        XCTAssertEqual(clock.voiced(atSound: 500), clock.voiced)
    }

    func testLettersOfNarration() {
        let book = BookWords(chapters: [
            (index: 0, words: SpokenText.words(in: "One fish, two")),
            (index: 1, words: SpokenText.words(in: "enormous fish")),
        ])
        XCTAssertEqual((0 ... 5).map(book.letters(before:)), [0, 4, 9, 13, 22, 27])
        XCTAssertEqual([-3, 0, 3.9, 4, 8, 21, 22, 900].map(book.word(atLetter:)), [0, 0, 0, 1, 1, 3, 4, 4])
        XCTAssertNil(BookWords(chapters: []).word(atLetter: 4))
    }

    func testABookKnowsWhereItsWordsAre() {
        let book = BookWords(chapters: [
            (index: 2, words: SpokenText.words(in: "One fish two")),
            (index: 3, words: []),
            (index: 5, words: SpokenText.words(in: "red fish")),
        ])
        XCTAssertEqual(book.count, 5)
        XCTAssertEqual(book.place(of: 4), BookWords.Place(chapter: 5, offset: 4, length: 4))
        XCTAssertNil(book.place(of: 5))
        XCTAssertEqual(Array(book.uses(of: book.id(of: "fish"))), [1, 4])
        XCTAssertEqual(book.id(of: "whale"), -1)
        XCTAssertEqual(book.word(chapter: 2, offset: 4), 1)
        XCTAssertEqual(book.word(chapter: 2, offset: 5), 1)
        XCTAssertEqual(book.word(chapter: 4, offset: 0), 3)
        XCTAssertEqual(book.word(chapter: 9, offset: 0), 4)
        XCTAssertNil(BookWords(chapters: []).word(chapter: 0, offset: 0))
    }

    // MARK: Hearing

    /// A made-up book with a small vocabulary, so phrases nearly repeat all the time.
    private func madeUpBook(words count: Int, seed: UInt64 = 7) -> [String] {
        var random = Steady(state: seed)
        let syllables = ["ba", "ko", "ri", "ten", "lu", "sha", "mo", "vi", "da", "per"]
        let vocabulary = (0 ..< 900).map { (n: Int) -> String in
            [syllables[n % 10], syllables[(n / 10) % 10], syllables[n / 100]].joined()
        }
        return (0 ..< count).map { _ in
            // Low numbers far more often, as in any language.
            let r = Double.random(in: 0 ..< 1, using: &random)
            return vocabulary[Int(r * r * r * 900)]
        }
    }

    private struct Steady: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
    }

    private func index(_ words: [String]) -> BookWords {
        BookWords(chapters: [(index: 0, words: SpokenText.words(in: words.joined(separator: " ")))])
    }

    /// Says the words one at a time as speech-to-text does: a growing guess, settled now and then.
    private struct Voice {
        var heard = HeardWords()
        private var sentence: [String] = []

        mutating func say(_ word: String, to matcher: inout NarrationMatcher) {
            sentence.append(word)
            if sentence.count == 9 {
                heard.settle(sentence.joined(separator: " "))
                sentence = []
            } else {
                heard.guess(sentence.joined(separator: " "))
            }
            _ = matcher.hear(heard)
        }
    }

    func testGuessesAreReplacedAndSettledTextKept() {
        var heard = HeardWords()
        heard.guess("the see")
        heard.guess("the sea was")
        XCTAssertEqual(heard.words, ["the", "sea", "was"])
        heard.settle("the sea was calm")
        heard.guess("and")
        XCTAssertEqual(heard.words, ["the", "sea", "was", "calm", "and"])
        XCTAssertEqual(heard.total, 5)
        for _ in 0 ..< 20 { heard.settle("one two three") }
        XCTAssertEqual(heard.words.count, HeardWords.kept)
        XCTAssertEqual(heard.total, 64)
    }

    func testFindsTheNarrationAndStaysWithItThroughMistakes() throws {
        let words = madeUpBook(words: 20000)
        var matcher = NarrationMatcher(book: index(words))
        var voice = Voice()
        var random = Steady(state: 99)
        for i in 9000 ..< 9400 {
            // One word in ten is misheard, and one in twenty missed.
            let chance = Int.random(in: 0 ..< 100, using: &random)
            if chance < 5 { continue }
            voice.say(chance < 15 ? "umbrella" : words[i], to: &matcher)
            if i >= 9030 {
                XCTAssertEqual(Double(try XCTUnwrap(matcher.place)), Double(i), accuracy: 6)
            }
        }
        XCTAssertFalse(matcher.isLost)
    }

    /// Audible's 30 seconds back or ahead, and a jump to another chapter.
    func testFollowsSkips() throws {
        let words = madeUpBook(words: 20000)
        var matcher = NarrationMatcher(book: index(words))
        var voice = Voice()
        var at = 5000
        for skip in [0, -80, 90, 6000, -9000] {
            at += skip
            for _ in 0 ..< 40 {
                voice.say(words[at], to: &matcher)
                at += 1
            }
            XCTAssertEqual(Double(try XCTUnwrap(matcher.place)), Double(at - 1), accuracy: 2, "after a skip of \(skip)")
        }
    }

    /// Something else playing (credits, a song) leaves the place where it was, and says so.
    func testOtherSpeechDoesNotMoveThePlace() throws {
        let words = madeUpBook(words: 12000)
        var matcher = NarrationMatcher(book: index(words))
        var voice = Voice()
        for i in 3000 ..< 3040 { voice.say(words[i], to: &matcher) }
        let place = try XCTUnwrap(matcher.place)
        let other = madeUpBook(words: 200, seed: 12345)
        for word in other { voice.say(word, to: &matcher) }
        XCTAssertEqual(Double(try XCTUnwrap(matcher.place)), Double(place), accuracy: 30)
        XCTAssertTrue(matcher.isLost)
        // And the book again.
        for i in 3040 ..< 3070 { voice.say(words[i], to: &matcher) }
        XCTAssertEqual(matcher.place, 3069)
        XCTAssertFalse(matcher.isLost)
    }

    /// A passage the book has twice is only taken when the page on screen says which.
    func testRepeatedPassageGoesByThePageOnScreen() {
        var words = madeUpBook(words: 12000)
        words.replaceSubrange(10000 ..< 10040, with: words[2000 ..< 2040])
        let book = index(words)
        for (hint, expected) in [(nil, nil), (2100, 2019), (9900, 10019), (6000, nil)] as [(Int?, Int?)] {
            var matcher = NarrationMatcher(book: book, hint: hint)
            var voice = Voice()
            for i in 2000 ..< 2020 { voice.say(words[i], to: &matcher) }
            XCTAssertEqual(matcher.place, expected, "hint \(String(describing: hint))")
        }
    }

    func testAFewWordsAreNotEnough() {
        let words = madeUpBook(words: 5000)
        var matcher = NarrationMatcher(book: index(words))
        var voice = Voice()
        for i in 700 ..< 705 { voice.say(words[i], to: &matcher) }
        XCTAssertNil(matcher.place)
        var empty = NarrationMatcher(book: BookWords(chapters: []))
        for word in words.prefix(20) { voice.say(word, to: &empty) }
        XCTAssertNil(empty.place)
    }

    // MARK: Counting along

    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    private func chapter(_ index: Int, _ percent: Double, _ seconds: Int?) -> Chapters.Chapter {
        Chapters.Chapter(index: index, title: "Chapter \(index)", startPercent: percent, endPercent: percent, audioStart: seconds, audioEnd: nil)
    }

    func testPaceUsesTheBestTimesThereAre() {
        let pinned = NarrationPace(characters: 100_000, chapters: [chapter(1, 10, 720), chapter(2, 50, 3500)], audioSeconds: 7200)
        XCTAssertEqual(pinned.source, .chapters)
        XCTAssertEqual(pinned.seconds(atCharacter: 10_000), 720, accuracy: 0.001)
        XCTAssertEqual(pinned.character(atSeconds: 3500), 50_000, accuracy: 0.001)
        XCTAssertEqual(NarrationPace(characters: 100_000, chapters: [], audioSeconds: 7200).source, .length)
        let guess = NarrationPace(characters: 148_000, chapters: [], audioSeconds: nil)
        XCTAssertEqual(guess.source, .estimate)
        XCTAssertEqual(guess.seconds(atCharacter: 1480), 100, accuracy: 0.01)
    }

    /// A character is a tenth of a second or so: the clock can't move in hundredths of a percent.
    func testTheClockMovesSmoothly() {
        var clock = NarrationClock(pace: NarrationPace(characters: 1_000_000, chapters: [], audioSeconds: 100_000), speed: 1)
        clock.start(atCharacter: 500_000, now: start)
        for tenth in 0 ..< 50 {
            let now = start.addingTimeInterval(Double(tenth) / 10)
            XCTAssertEqual(clock.character(at: now), 500_000 + Double(tenth), accuracy: 0.01)
        }
    }

    func testSpeedAndPausing() {
        var clock = NarrationClock(pace: NarrationPace(characters: 100_000, chapters: [], audioSeconds: 10_000), speed: 1.5)
        clock.start(atCharacter: 1000, now: start)
        XCTAssertEqual(clock.character(at: start.addingTimeInterval(20)), 1300, accuracy: 0.01)
        clock.pause(at: start.addingTimeInterval(20))
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(clock.character(at: start.addingTimeInterval(500)), 1300, accuracy: 0.01)
        clock.resume(at: start.addingTimeInterval(500))
        clock.setSpeed(2, now: start.addingTimeInterval(510))
        XCTAssertTrue(clock.isRunning)
        XCTAssertEqual(clock.character(at: start.addingTimeInterval(520)), 1300 + 150 + 200, accuracy: 0.01)
        // Pausing can be noticed late, and backdated.
        clock.pause(at: start.addingTimeInterval(515))
        XCTAssertEqual(clock.character(at: start.addingTimeInterval(600)), 1300 + 150 + 100, accuracy: 0.01)
        XCTAssertEqual(NarrationClock.clamp(1.234), 1.25)
        XCTAssertEqual(NarrationClock.clamp(9), 3.5)
        XCTAssertEqual(NarrationClock.clamp(.nan), 1)
    }

    /// With no chapter times, each tapped line teaches the clock this narrator's speed.
    func testTappedLinesTeachTheSpeedOnlyWithoutChapterTimes() {
        // The narrator really reads 12 characters a second, not the usual 14.8.
        var clock = NarrationClock(pace: NarrationPace(characters: 600_000, chapters: [], audioSeconds: nil), speed: 1)
        clock.start(atCharacter: 1000, now: start)
        clock.start(atCharacter: 1000 + 12 * 300, now: start.addingTimeInterval(300))
        let later = clock.character(at: start.addingTimeInterval(600))
        XCTAssertEqual(later, 1000 + 12 * 600, accuracy: 60)
        // A tap far away is a skip in the audiobook, not a speed.
        let learned = clock.pace.stretch
        clock.start(atCharacter: 90_000, now: start.addingTimeInterval(700))
        XCTAssertEqual(clock.pace.stretch, learned)

        var pinned = NarrationClock(
            pace: NarrationPace(characters: 100_000, chapters: [chapter(1, 10, 720)], audioSeconds: 7200), speed: 1
        )
        pinned.start(atCharacter: 20_000, now: start)
        pinned.start(atCharacter: 24_000, now: start.addingTimeInterval(300))
        XCTAssertEqual(pinned.pace.stretch, 1)
    }

    func testBetterTimesKeepThePlace() {
        var clock = NarrationClock(pace: NarrationPace(characters: 100_000, chapters: [], audioSeconds: nil), speed: 1)
        clock.start(atCharacter: 40_000, now: start)
        let now = start.addingTimeInterval(10)
        let before = clock.character(at: now)
        clock.use(NarrationPace(characters: 100_000, chapters: [chapter(1, 10, 720)], audioSeconds: 7200), now: now)
        XCTAssertTrue(clock.isRunning)
        XCTAssertEqual(clock.character(at: now), before, accuracy: 0.01)
        XCTAssertEqual(clock.pace.source, .chapters)
    }

    // MARK: Noticing a pause in Audible

    func testNoticesPausesOnlyOnceSomethingPlayed() {
        var watch = PlaybackWatch()
        // Listening on a speaker in the kitchen: this phone never plays anything.
        for second in 0 ..< 10 { XCTAssertNil(watch.sample(isPlaying: false, now: start.addingTimeInterval(Double(second)))) }
        XCTAssertNil(watch.sample(isPlaying: true, now: start.addingTimeInterval(10)))
        XCTAssertNil(watch.sample(isPlaying: false, now: start.addingTimeInterval(11)))
        XCTAssertNil(watch.sample(isPlaying: true, now: start.addingTimeInterval(12)))
        XCTAssertNil(watch.sample(isPlaying: false, now: start.addingTimeInterval(13)))
        // Backdated to when it was last heard.
        XCTAssertEqual(watch.sample(isPlaying: false, now: start.addingTimeInterval(14)), .paused(start.addingTimeInterval(12)))
        XCTAssertNil(watch.sample(isPlaying: false, now: start.addingTimeInterval(15)))
        XCTAssertEqual(watch.sample(isPlaying: true, now: start.addingTimeInterval(60)), .resumed(start.addingTimeInterval(60)))
    }
}
