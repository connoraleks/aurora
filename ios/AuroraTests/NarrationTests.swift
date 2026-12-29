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
        XCTAssertEqual(words.last, SpokenWord(key: "ran", offset: ran.location, length: 3, endsSentence: true))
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

    /// "He said" and the like, however it's printed; nothing else.
    func testWhoIsTalking() {
        func tags(_ text: String) -> [String] {
            let words = SpokenText.words(in: text)
            return SpokenText.tags(in: words).map { words[$0].map(\.key).joined(separator: " ") }
        }
        XCTAssertEqual(tags("“Come,” he said, “or stay.”"), ["he said"])
        XCTAssertEqual(tags("\"Come,\" said Mrs. Hudson sharply. \"Or stay.\""), ["said mrs hudson sharply"])
        XCTAssertEqual(tags("‘Don’t come,’ she asked. ‘The boys’ room is full.’ ‘Oh?’ he said. ‘Is it?’"), ["she asked", "he said"])
        XCTAssertEqual(tags("'Don't come,' she asked. 'It's full.'"), ["she asked"])
        XCTAssertEqual(tags("« Come », said Anne. « Or stay. »"), ["said anne"])
        XCTAssertEqual(tags("“Come,” said Anne. She went to the door. “Or stay.”"), ["said anne"])
        XCTAssertEqual(tags("It was late. She turned and said, “Come.” He rose."), ["she turned and said"])
        XCTAssertEqual(tags("“Come,” said Anne, who had been standing by the window since early that morning. “Or stay.”"), ["said anne"])
        XCTAssertEqual(tags("“He told me ‘no’ and ‘never,’ which is all he said.” “Come.”"), [])
        XCTAssertEqual(tags("“Come.” He nodded. “Or stay.”"), [])
        XCTAssertEqual(tags("He said it was late. She asked why."), [])
        XCTAssertEqual(tags("“Come,” he said"), [])
        XCTAssertEqual(tags(""), [])
        // In a paragraph of its own, somebody else's words don't count.
        let text = "“Come.”\n\nHe said it was late."
        let parts = ["“Come.”", "He said it was late."].map { (text as NSString).range(of: $0) }
        XCTAssertEqual(SpokenText.tags(in: SpokenText.words(in: text, paragraphs: parts)), [])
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

    /// The follower against a made-up narrator, whose words have the sounds they're spelled
    /// with: hums for vowels, hiss for an "s", next to nothing for a "t".
    private struct Narrator {
        static let rate = 16_000.0
        let book: BookWords
        var samples: [Float] = []
        /// When each word starts and ends, in seconds of sound.
        var times: [ClosedRange<Double>] = []
        /// Which words those are.
        var said: [Int] = []
        private var random = Steady(state: 11)

        init(book: BookWords) { self.book = book }

        mutating func pause(_ seconds: Double) {
            samples += (0 ..< Int(seconds * Self.rate)).map { _ in Float.random(in: -0.0005 ... 0.0005, using: &random) }
        }

        /// Reads these words at a pace (1 is ordinary), pausing where the text does.
        mutating func read(_ words: Range<Int>, pace: Double) {
            for word in words {
                let start = Double(samples.count) / Self.rate
                for (sound, seconds) in SpokenSound.sounds(of: book.key(of: word)) {
                    // No two people say it quite alike.
                    let length = seconds * 0.8 / pace * Double.random(in: 0.7 ... 1.3, using: &random)
                    let (hums, hiss): ([(Double, Double)], Double) = switch sound {
                    case .open, .round, .front, .other: ([(200, 0.1), (700, 0.07), (1300, 0.05), (2600, 0.04)], 0.02)
                    case .nasal, .liquid: ([(200, 0.05), (700, 0.02), (1300, 0.01)], 0.005)
                    case .hiss: ([], 0.12)
                    case .breath: ([], 0.03)
                    case .stop, .voicedStop: ([(200, 0.004)], 0.004)
                    case .silence: ([], 0)
                    }
                    for _ in 0 ..< Int(length * Self.rate) {
                        let time = Double(samples.count) / Self.rate
                        let hum = hums.reduce(0) { $0 + sin(2 * .pi * $1.0 * time) * $1.1 }
                        samples.append(Float(hum + Double.random(in: -1 ... 1, using: &random) * hiss))
                    }
                }
                times.append(start ... Double(samples.count) / Self.rate)
                said.append(word)
                if book.isBeforePause(word) { pause(Double.random(in: 0.2 ... 0.9, using: &random)) }
            }
        }

        /// Plays it to a follower the way it arrives on a phone: speech-to-text sends the last
        /// second's words together, dated by their end and leaving out the newest. Says which
        /// word was shown at each hundredth of a second.
        func play(to follower: inout NarrationFollower, speechToText: Bool = true) -> [Int?] {
            var meter = VoiceMeter(sampleRate: Self.rate)
            var next = 0
            return meter.add(samples).enumerated().map { i, frame in
                follower.hear(frame)
                let now = Double(i + 1) / 100
                if speechToText, (i + 1) % 96 == 0 {
                    while next < times.count, times[next].upperBound < now - 0.25 {
                        // What the matcher says about each "he said" gone by.
                        if next > 0, let tag = book.tag(after: said[next - 1]), tag.upperBound == said[next] { follower.hear(tag: tag, wasSaid: false) }
                        if let tag = book.tag(endingWith: said[next]) { follower.hear(tag: tag, wasSaid: true) }
                        follower.hear(word: said[next], at: now)
                        next += 1
                    }
                }
                return follower.word()
            }
        }

        /// How far off the glow was when it got to each word after the first few seconds.
        func errors(_ shown: [Int?]) -> [Double] {
            times.indices.filter { times[$0].lowerBound > 5 }.map { n in
                let reached = shown.firstIndex { ($0 ?? -1) >= said[n] } ?? shown.count
                return abs(Double(reached + 1) / 100 - times[n].lowerBound)
            }.sorted()
        }
    }

    private func novel(_ words: Int = 200) -> BookWords {
        let text = """
        It is a rule with me, that a person who can write a long letter with ease, cannot write ill. \
        My style of writing is very different from yours. Oh! cried Miss Bingley, Charles writes in \
        the most careless way imaginable; he leaves out half his words, and blots the rest. My ideas \
        flow so rapidly that I have not time to express them, by which means my letters sometimes \
        convey no ideas at all to my correspondents. Your humility, Mr. Bingley, must disarm reproof.\n
        """
        let once = SpokenText.words(in: text).count
        return BookWords(chapters: [(index: 0, words: SpokenText.words(in: String(repeating: text, count: words / once + 1)))])
    }

    /// Slow, ordinary and at double speed: the glow is on the word as it starts.
    func testTheGlowJumpsWithTheVoice() {
        for pace in [0.7, 1, 1.5, 2] {
            var narrator = Narrator(book: novel())
            narrator.pause(1)
            narrator.read(0 ..< 160, pace: pace)
            var follower = NarrationFollower(book: narrator.book)
            let shown = narrator.play(to: &follower)
            let errors = narrator.errors(shown)
            XCTAssertLessThan(errors[errors.count / 2], 0.05, "half the words, pace \(pace)")
            XCTAssertLessThan(errors[errors.count * 9 / 10], 0.2, "nine in ten, pace \(pace)")
            var last = 0
            for word in shown.compactMap({ $0 }) {
                XCTAssertGreaterThanOrEqual(word, last)
                last = word
            }
        }
    }

    private static let dialogue = """
        “It is a rule with me,” said Bingley, “that a person who can write a long letter with ease cannot write ill.” \
        “My style of writing is very different from yours,” he answered. “Charles writes in the most careless way \
        imaginable,” cried his sister. “He leaves out half his words, and blots the rest.” She laughed. “My ideas flow \
        so rapidly that I have not time to express them,” he said. “Your humility must disarm reproof.”

        """

    private func dialogue(_ times: Int) -> BookWords {
        BookWords(chapters: [(index: 0, words: SpokenText.words(in: String(repeating: Self.dialogue, count: times)))])
    }

    /// A cast reads what's said and leaves out who says it: the glow goes with them.
    func testTheGlowStepsOverWhatNobodySays() throws {
        let book = dialogue(6)
        let tags = (0 ..< book.count).compactMap(book.tag(after:))
        XCTAssertEqual(tags.count, 24)
        for pace in [1, 1.5] {
            var narrator = Narrator(book: book)
            var from = 0
            for tag in tags {
                narrator.read(from ..< tag.lowerBound, pace: pace)
                from = tag.upperBound
            }
            var follower = NarrationFollower(book: book)
            let shown = narrator.play(to: &follower)
            var late: [Double] = []
            for tag in tags where tag.upperBound < from {
                let start = narrator.times[try XCTUnwrap(narrator.said.firstIndex(of: tag.upperBound))].lowerBound
                late.append(Double(try XCTUnwrap(shown.firstIndex { ($0 ?? -1) >= tag.upperBound })) / 100 - start)
            }
            late.sort()
            XCTAssertLessThan(late[late.count / 2], 0.3, "half of them, pace \(pace)")
            XCTAssertLessThan(late[late.count * 9 / 10], 1, "nine in ten, pace \(pace)")
        }
    }

    /// Read out in full, as most books are, the same text is followed word by word.
    func testTheGlowStaysForWhatIsSaid() {
        var narrator = Narrator(book: dialogue(6))
        narrator.read(0 ..< narrator.book.count - 10, pace: 1)
        var follower = NarrationFollower(book: narrator.book)
        let errors = narrator.errors(narrator.play(to: &follower))
        XCTAssertLessThan(errors[errors.count / 2], 0.05)
        XCTAssertLessThan(errors[errors.count * 95 / 100], 0.3)
    }

    /// It learns what this narrator does, and never takes it for certain.
    func testHowOftenANarratorLeavesThemOut() {
        var follower = NarrationFollower(book: dialogue(40))
        let atFirst = follower.leavesOut
        for i in 0 ..< 30 { follower.hear(tag: i * 10 ..< i * 10 + 2, wasSaid: false) }
        XCTAssertGreaterThan(follower.leavesOut, 0.7)
        XCTAssertLessThan(follower.leavesOut, 0.9)
        // The same one again says nothing new.
        let before = follower.leavesOut
        follower.hear(tag: 290 ..< 292, wasSaid: true)
        XCTAssertEqual(follower.leavesOut, before)
        for i in 30 ..< 60 { follower.hear(tag: i * 10 ..< i * 10 + 2, wasSaid: true) }
        XCTAssertLessThan(follower.leavesOut, atFirst)
        XCTAssertGreaterThan(follower.leavesOut, 0)
    }

    /// It holds in a pause however long, and sets off when the voice does.
    func testTheGlowWaitsForThePauseToEnd() throws {
        var narrator = Narrator(book: novel())
        // Up to "ill.", then nothing for five seconds.
        narrator.read(0 ..< 20, pace: 1)
        narrator.pause(5)
        let end = narrator.times[19].upperBound
        narrator.read(20 ..< 40, pace: 1)
        var follower = NarrationFollower(book: narrator.book)
        let shown = narrator.play(to: &follower)
        for time in stride(from: end + 0.3, to: narrator.times[20].lowerBound - 0.05, by: 0.1) {
            XCTAssertEqual(shown[Int(time * 100)], 19, "at \(time) s")
        }
        XCTAssertEqual(try XCTUnwrap(shown[Int(narrator.times[20].lowerBound * 100) + 15]), 20)
    }

    /// Skips either way are followed at once; a changed mind is no step back.
    func testTheGlowFollowsSkips() throws {
        var follower = NarrationFollower(book: novel(3000))
        XCTAssertNil(follower.word())
        for _ in 0 ..< 100 { follower.hear(VoiceFrame(levels: .zero, floor: SIMD8(repeating: -9))) }
        for word in [500, 2000, 2700, 40, 0] {
            follower.hear(word: word, at: follower.seconds)
            XCTAssertEqual(try XCTUnwrap(follower.word()), word, accuracy: 2)
        }
        follower.hear(word: 100, at: follower.seconds)
        let shown = try XCTUnwrap(follower.word())
        follower.hear(word: 98, at: follower.seconds)
        XCTAssertEqual(follower.word(), shown)
        follower.hear(word: 90_000, at: follower.seconds)
        follower.hear(word: -1, at: follower.seconds)
        XCTAssertEqual(follower.word(), shown)
    }

    /// A long listen, further than the text it lays out at a time.
    func testTheGlowKeepsGoingThroughALongBook() throws {
        var narrator = Narrator(book: novel(1400))
        narrator.read(300 ..< 1300, pace: 2)
        var follower = NarrationFollower(book: narrator.book)
        let errors = narrator.errors(narrator.play(to: &follower))
        XCTAssertLessThan(errors[errors.count / 2], 0.05)
        XCTAssertLessThan(try XCTUnwrap(errors.last), 1.5)
    }

    /// With no sound to go by it carries on at the pace so far, and not for long. With sound
    /// but no news it stops after a few seconds: the narrator could be reading anything.
    func testTheGlowOnlyGuessesForAMoment() throws {
        var follower = NarrationFollower(book: novel())
        for _ in 0 ..< 100 { follower.hear(nil) }
        follower.hear(word: 60, at: 1)
        for _ in 0 ..< 100 { follower.hear(nil) }
        XCTAssertGreaterThan(try XCTUnwrap(follower.word()), 60)
        for _ in 0 ..< 2000 { follower.hear(nil) }
        XCTAssertLessThan(try XCTUnwrap(follower.word()), 68)

        let hum = VoiceFrame(levels: .zero, floor: SIMD8(repeating: -9))
        follower.hear(word: 100, at: follower.seconds)
        for _ in 0 ..< 2000 { follower.hear(hum) }
        XCTAssertLessThan(try XCTUnwrap(follower.word()), 125)
    }

    /// Wireless headphones and the reader's own setting: a moment ago, or a moment on.
    func testTheGlowCanRunLateOrEarly() throws {
        var narrator = Narrator(book: novel())
        narrator.read(0 ..< 60, pace: 1)
        func shown(ago: Double) -> [Int?] {
            var follower = NarrationFollower(book: narrator.book)
            var meter = VoiceMeter(sampleRate: Narrator.rate)
            var said = 0
            return meter.add(narrator.samples).enumerated().map { i, frame in
                follower.hear(frame)
                while said < 60, narrator.times[said].upperBound < Double(i) / 100 - 0.25 {
                    follower.hear(word: said, at: Double(i + 1) / 100)
                    said += 1
                }
                return follower.word(ago: ago)
            }
        }
        func lateness(_ shown: [Int?]) -> Double {
            let all = (15 ..< 55).map { n in Double(shown.firstIndex { ($0 ?? -1) >= n } ?? 0) / 100 - narrator.times[n].lowerBound }
            return all.sorted()[all.count / 2]
        }
        XCTAssertEqual(lateness(shown(ago: 0)), 0, accuracy: 0.05)
        XCTAssertEqual(lateness(shown(ago: 0.4)), 0.4, accuracy: 0.05)
        XCTAssertEqual(lateness(shown(ago: -0.1)), -0.1, accuracy: 0.06)
    }

    func testTheMeterHearsLowAndHighOverHiss() throws {
        var random = Steady(state: 3)
        var meter = VoiceMeter(sampleRate: 48_000)
        func play(_ hertz: Double, _ loudness: Double, seconds: Double) -> [VoiceFrame] {
            meter.add((0 ..< Int(seconds * 48_000)).map { n in
                Float(sin(2 * .pi * hertz * Double(n) / 48_000) * loudness + Double.random(in: -0.001 ... 0.001, using: &random))
            })
        }
        let silence = play(0, 0, seconds: 1)
        XCTAssertEqual(silence.count, 100)
        XCTAssertTrue(silence.allSatisfy(\.isQuiet))
        _ = play(250, 0.1, seconds: 1)
        let high = try XCTUnwrap(play(5000, 0.1, seconds: 1).last)
        XCTAssertGreaterThan(high.levels[4], high.levels[0] + 2)
        XCTAssertFalse(high.isQuiet)
        let low = try XCTUnwrap(play(250, 0.1, seconds: 1).last)
        XCTAssertGreaterThan(low.levels[0], low.levels[4] + 2)
        XCTAssertTrue(try XCTUnwrap(play(0, 0, seconds: 1).last).isQuiet)
        // A pause this long doesn't pass for the voice.
        XCTAssertTrue(try XCTUnwrap(play(0, 0, seconds: 40).last).isQuiet)
    }

    func testTheSoundsOfAWord() {
        func sounds(_ word: String) -> [SpokenSound] { SpokenSound.sounds(of: word).map(\.sound) }
        XCTAssertEqual(sounds("syllables"), [.hiss, .front, .liquid, .open, .voicedStop, .liquid, .hiss])
        XCTAssertEqual(sounds("night"), [.nasal, .front, .stop])
        XCTAssertEqual(sounds("looked"), [.liquid, .round, .stop, .voicedStop])
        XCTAssertEqual(sounds("the"), [.breath, .front])
        XCTAssertEqual(sounds("queen"), [.stop, .liquid, .front, .nasal])
        XCTAssertEqual(sounds("2500"), [.other, .other, .other])
        XCTAssertEqual(sounds("я"), [.other])
    }

    func testWhereANarratorPauses() {
        let text = "One fish, two"
        let book = BookWords(chapters: [
            (index: 0, words: SpokenText.words(in: "Chapter OneIt was", paragraphs: [NSRange(location: 0, length: 11), NSRange(location: 11, length: 6)])),
            (index: 1, words: SpokenText.words(in: text)),
        ])
        XCTAssertEqual((0 ..< 7).map(book.isBeforePause), [false, true, false, true, false, true, true])
        XCTAssertEqual((0 ..< 7).map(book.key(of:)), ["chapter", "one", "it", "was", "one", "fish", "two"])
    }

    func testLettersOfNarration() {
        let book = BookWords(chapters: [
            (index: 0, words: SpokenText.words(in: "One fish, two")),
            (index: 1, words: SpokenText.words(in: "enormous fish")),
        ])
        XCTAssertEqual((0 ... 5).map(book.letters(before:)), [0, 4, 9, 13, 22, 27])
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

    /// One word past a "he said" nobody read is enough to know, and so is the "he said" itself.
    func testKnowsWhichWordsWereLeftOut() throws {
        let book = dialogue(2)
        let first = try XCTUnwrap(book.tag(after: 5))
        XCTAssertEqual(first, 6 ..< 8)
        var matcher = NarrationMatcher(book: book, hint: 0)
        var heard = HeardWords()
        heard.guess("It is a rule with me that a person")
        XCTAssertTrue(matcher.hear(heard))
        heard.guess("It is a rule with me that a person who can write")
        _ = matcher.hear(heard)
        XCTAssertEqual(matcher.lastTag?.words, first)
        XCTAssertEqual(matcher.lastTag?.wasSaid, false)
        // At the next: said, this time.
        heard.settle("It is a rule with me that a person who can write a long letter with ease cannot write ill")
        _ = matcher.hear(heard)
        heard.guess("My style of writing is very different from yours")
        _ = matcher.hear(heard)
        let second = try XCTUnwrap(book.tag(after: try XCTUnwrap(matcher.place)))
        heard.guess("My style of writing is very different from yours he answered Charles")
        _ = matcher.hear(heard)
        XCTAssertEqual(matcher.place, second.upperBound)
        XCTAssertEqual(matcher.lastTag?.words, second)
        XCTAssertEqual(matcher.lastTag?.wasSaid, true)
        // And left out: "He" is what comes next.
        heard.settle("My style of writing is very different from yours he answered Charles writes in the most careless way imaginable")
        _ = matcher.hear(heard)
        let third = try XCTUnwrap(book.tag(after: try XCTUnwrap(matcher.place)))
        heard.guess("He")
        _ = matcher.hear(heard)
        XCTAssertEqual(matcher.place, third.upperBound)
        XCTAssertEqual(matcher.lastTag?.wasSaid, false)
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
