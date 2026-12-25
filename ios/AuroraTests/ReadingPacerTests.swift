@testable import Aurora
import XCTest

/// Going through a book at so many words a minute.
final class ReadingPacerTests: XCTestCase {
    private func book(_ chapters: [String]) -> BookWords {
        BookWords(chapters: chapters.enumerated().map { (index: $0.offset, words: SpokenText.words(in: $0.element)) })
    }

    private func pace(_ pacer: inout ReadingPacer, seconds: Double) -> Int {
        (0 ..< Int((seconds * 10).rounded())).reduce(0) { sum, _ in sum + pacer.advance(by: 0.1).words }
    }

    /// Whatever the words are like, a minute of the book is as many words as asked for.
    func testItKeepsToTheSpeedAskedFor() {
        let text = String(repeating: "The lamp was still turning, west and then north; nobody extraordinary had noticed. ", count: 60)
        for speed in [100, 240, 600] {
            var pacer = ReadingPacer(book: book([text, text]), speed: speed)
            XCTAssertEqual(pace(&pacer, seconds: 60), speed, accuracy: 6)
        }
    }

    func testLongWordsAndPunctuationTakeLonger() {
        func seconds(on word: Int, in text: String) -> Double {
            var pacer = ReadingPacer(book: book([text]), speed: 240)
            pacer.go(to: word, resting: 0)
            var ticks = 0
            while pacer.word == word { _ = pacer.advance(by: 0.01); ticks += 1 }
            return Double(ticks) / 100
        }
        let text = "a cat extraordinarily sat, a cat sat down"
        XCTAssertGreaterThan(seconds(on: 2, in: text), seconds(on: 1, in: text) * 2)
        XCTAssertGreaterThan(seconds(on: 3, in: text), seconds(on: 6, in: text) * 1.3, "a beat at the comma")
    }

    func testItRestsBeforeMovingAndStopsAtTheEnd() {
        var pacer = ReadingPacer(book: book(["one two", "three four"]), speed: 60)
        pacer.go(to: 1, resting: 2)
        XCTAssertEqual(pacer.advance(by: 1.5).seconds, 0)
        XCTAssertEqual(pacer.word, 1)
        XCTAssertEqual(pacer.advance(by: 1).seconds, 0.5, accuracy: 0.001, "only the reading counts")
        let read = pacer.advance(by: 60)
        XCTAssertEqual(read.words, 3)
        XCTAssertTrue(pacer.isAtEnd)
        XCTAssertEqual(pacer.advance(by: 60).words, 0)
        XCTAssertNil(pacer.book.place(of: pacer.word))
        var empty = ReadingPacer(book: book([]), speed: 240)
        XCTAssertTrue(empty.isAtEnd)
        XCTAssertEqual(empty.advance(by: 1).words, 0)
    }

    func testSpeedsStayWithinReason() {
        var pacer = ReadingPacer(book: book(["one"]), speed: 5)
        XCTAssertEqual(pacer.speed, 100)
        pacer.setSpeed(5000)
        XCTAssertEqual(pacer.speed, 600)
    }

    // MARK: Training

    func testSpeedingUpIsAskedForAndGoesByReadingTime() {
        var training = SpeedTraining()
        XCTAssertFalse(training.read(seconds: 900, words: 0), "off unless chosen")
        training.speedsUp = true
        XCTAssertFalse(training.read(seconds: 299, words: 0))
        XCTAssertTrue(training.read(seconds: 1, words: 0))
        XCTAssertFalse(training.read(seconds: 299, words: 0))
        XCTAssertTrue(training.read(seconds: 1, words: 0))
    }

    func testTheLastThreeTimesAreKept() throws {
        var training = SpeedTraining()
        for words in [400, 460, 480, 500] {
            _ = training.read(seconds: 120, words: words)
            training.finish()
        }
        _ = training.read(seconds: 60, words: 900)
        training.finish()
        XCTAssertEqual(training.recent, [230, 240, 250], "a minute is too short to count")
        training.speedsUp = true
        let saved = try JSONDecoder().decode(SpeedTraining.self, from: JSONEncoder().encode(training))
        XCTAssertEqual(saved.recent, [230, 240, 250])
        XCTAssertTrue(saved.speedsUp)
    }
}
