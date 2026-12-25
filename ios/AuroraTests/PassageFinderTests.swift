@testable import Aurora
import XCTest

/// Finding the words a clubmate marked in the reader's own copy of the book.
final class PassageFinderTests: XCTestCase {
    /// One chapter from `from` to `to` percent, its paragraphs run together as the reader has them.
    private func chapter(_ index: Int, _ text: String, from: Double, to: Double) -> PassageChapter {
        PassageChapter(index: index, words: SpokenText.words(in: text), length: (text as NSString).length, from: from, to: to)
    }

    private func words(_ place: PassagePlace?, in text: String) -> String? {
        place.map { (text as NSString).substring(with: NSRange(location: $0.offset, length: $0.length)) }
    }

    func testTheSameWordsInTheSameCopy() {
        let text = "It was late. The quiet was worse than the noise. She waited by the lamp."
        let place = PassageFinder.find(quote: "The quiet was worse than the noise.", near: 41, in: [chapter(3, text, from: 40, to: 42)])
        XCTAssertEqual(place?.chapter, 3)
        XCTAssertEqual(words(place, in: text), "The quiet was worse than the noise")
    }

    func testQuoteMarksDashesHyphensAndDropCapsDontMatter() {
        let text = "\u{201C}T he won\u{AD}der\u{AD}ful, well-known lamp\u{2014}the one she\u{2019}d kept\u{201D} went out."
        let place = PassageFinder.find(quote: "\"The wonderful, well known lamp - the one she'd kept\"", near: 10, in: [chapter(0, text, from: 9, to: 11)])
        XCTAssertEqual(words(place, in: text), "T he won\u{AD}der\u{AD}ful, well-known lamp\u{2014}the one she\u{2019}d kept")
    }

    func testTheSameShortWordsTwiceTakesTheNearest() {
        let filler = String(repeating: "Rain fell on the roof all night long. ", count: 20)
        let text = "Come home. " + filler + "Come home. " + filler
        let near = { (percent: Double) in
            PassageFinder.find(quote: "Come home.", near: percent, in: [self.chapter(0, text, from: 50, to: 52)])
        }
        XCTAssertEqual(near(50)?.offset, 0)
        XCTAssertEqual(near(51)?.offset, ("Come home. " + filler as NSString).length)
    }

    func testTheNearestAcrossChapters() {
        let chapters = [chapter(1, "Come home. The door was open.", from: 40, to: 42), chapter(2, "Nobody came. Come home.", from: 42, to: 44)]
        XCTAssertEqual(PassageFinder.find(quote: "Come home", near: 40.3, in: chapters)?.chapter, 1)
        XCTAssertEqual(PassageFinder.find(quote: "Come home", near: 43.9, in: chapters)?.chapter, 2)
    }

    /// The same words far away are another line, not this one.
    func testFarAwayWordsDontCount() {
        let text = "Come home. The door was open."
        XCTAssertNil(PassageFinder.find(quote: "Come home", near: 60, in: [chapter(0, text, from: 40, to: 42)]))
        XCTAssertNil(PassageFinder.find(quote: "Come home", near: 42, in: [chapter(0, "Nothing like it here.", from: 40, to: 42)]))
        XCTAssertNil(PassageFinder.find(quote: "\u{2026}", near: 41, in: [chapter(0, text, from: 40, to: 42)]))
    }

    func testACorrectedWordInTheMiddle() {
        let text = "Then the long grey road ran down to the harbour and she followed it until the lamps gave out. Rain."
        let quote = "the long grey road ran down to the harbor and she followed it until the lamps gave out"
        XCTAssertEqual(words(PassageFinder.find(quote: quote, near: 5, in: [chapter(0, text, from: 4, to: 6)]), in: text),
                       "the long grey road ran down to the harbour and she followed it until the lamps gave out")
    }

    /// A selection may stop inside a word; the whole word is marked.
    func testASelectionThatEndsInsideAWord() {
        let text = "The quiet was worse than the noise."
        XCTAssertEqual(words(PassageFinder.find(quote: "quiet was wor", near: 1, in: [chapter(0, text, from: 0, to: 2)]), in: text), "quiet was worse")
    }

    /// Marks for a long book are placed while someone reads, so this has to be quick.
    func testAWholeBooksWorthIsQuick() {
        let line = "The rain came down on the roof and the road and the river, and nobody at all came by. "
        let text = String(repeating: line, count: 600) + "The quiet was worse than the noise."
        let long = chapter(0, text, from: 40, to: 48)
        let start = Date()
        for _ in 0 ..< 20 { XCTAssertNotNil(PassageFinder.find(quote: "The quiet was worse than the noise.", near: 48, in: [long])) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }
}
