import NaturalLanguage
import XCTest
@testable import Aurora

/// The dictionary behind the word card: it is in the app, and finds a word in the form the page has it.
final class WordDefinitionsTests: XCTestCase {
    private func dictionary() throws -> WordDefinitions { try XCTUnwrap(WordDefinitions.bundled) }

    private func words(_ word: String, in sentence: String = "") throws -> [String] {
        try dictionary().entries(for: word, in: sentence).map(\.id)
    }

    func testAPossessiveIsLookedUpWithoutItsEnding() throws {
        for word in ["lummox's", "lummox\u{2019}s", "lummox", "Lummox"] {
            let entries = try dictionary().entries(for: word)
            XCTAssertEqual(entries.map(\.id), ["lummox|n"], word)
            XCTAssertEqual(entries.first?.meanings, ["an awkward stupid person"], word)
        }
        XCTAssertEqual(try words("Alzheimer\u{2019}s").first, "Alzheimer's|n")
        XCTAssertEqual(WordDefinitions.withoutPossessive("soldiers\u{2019}"), "soldiers")
        XCTAssertEqual(WordDefinitions.withoutPossessive("'"), "'")
    }

    func testFormsFindTheirWord() throws {
        let forms = [
            "categories": "category|n", "gestures": "gesture|v", "wanted": "want|v", "shoved": "shove|v", "feeling": "feel|v",
            "wore": "wear|v", "wagged": "wag|v", "went": "go|v", "does": "do|v", "going": "go|v", "leaves": "leaf|n", "mice": "mouse|n",
            "firemen": "fireman|n", "heavier": "heavy|a", "largest": "large|a", "lookin": "looking|n", "hath": "have|v",
        ]
        for (form, word) in forms {
            let found = try words(form)
            XCTAssertTrue(found.contains(word), "\(form): \(found)")
        }
    }

    func testShortWordsAreNotTakenForForms() throws {
        for (word, wrong) in [("his", "hi|n"), ("gas", "ga|n"), ("yes", "ye|pron"), ("her", "h|n")] {
            XCTAssertFalse(try words(word).contains(wrong), word)
        }
    }

    func testCapitalsMatter() throws {
        XCTAssertTrue(try words("March").contains("March|n"))
        XCTAssertTrue(try words("March").contains("march|v"), "it may only start a sentence")
        XCTAssertFalse(try words("march").contains("March|n"))
        XCTAssertFalse(try words("grant").contains("Grant|name"))
        XCTAssertFalse(try words("March").contains("MArch|n"))
    }

    /// A simulator made a moment ago can't read English yet: iOS calls every word "other" for a
    /// minute or so, and for more than two on a slow Mac of GitHub's. Waits until it knows "The", so
    /// the test below is about the app and not about that.
    private func waitForIOSToReadEnglish() async throws {
        let sentence = "The soldiers wear blue coats."
        // Asked for, since a new Mac of GitHub's waited five minutes for it to come by itself. Its
        // answer isn't waited for: it can stay away for good.
        NLTagger.requestAssets(for: .english, tagScheme: .nameTypeOrLexicalClass) { _, _ in }
        let giveUp = Date.now.addingTimeInterval(300)
        while Date.now < giveUp {
            _ = NLTagger.availableTagSchemes(for: .word, language: .english)
            let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
            tagger.string = sentence
            tagger.setLanguage(.english, range: sentence.startIndex..<sentence.endIndex)
            if tagger.tag(at: sentence.startIndex, unit: .word, scheme: .nameTypeOrLexicalClass).0 == .determiner { return }
            try await Task.sleep(for: .seconds(1))
        }
        XCTFail("iOS still can't read English after five minutes")
    }

    func testTheKindOfWordInTheSentenceComesFirst() async throws {
        try await waitForIOSToReadEnglish()
        XCTAssertEqual(try words("wear", in: "She wanted to wear the blue coat.").first, "wear|v")
        XCTAssertEqual(try words("wear", in: "The tires showed a lot of wear.").first, "wear|n")
        // Only iOS can tell here: the word before says nothing.
        XCTAssertEqual(try words("wear", in: "The soldiers wear blue coats.").first, "wear|v")
    }

    /// What decides when iOS has no answer.
    func testTheWordBeforeTellsTheKindWhenIOSCannot() {
        func kind(_ word: String, _ sentence: String, _ kinds: Set<WordDefinitions.Kind> = [.noun, .verb]) -> WordDefinitions.Kind? {
            WordDefinitions.kindFromTheWordBefore(word, in: sentence, among: kinds)
        }
        XCTAssertEqual(kind("wear", "She wanted to wear the blue coat."), .verb)
        XCTAssertEqual(kind("wear", "\u{201C}I wear it,\u{201D} she said."), .verb)
        XCTAssertEqual(kind("wear", "He didn\u{2019}t wear it."), .verb)
        XCTAssertEqual(kind("wear", "The tires showed a lot of wear."), .noun)
        XCTAssertNil(kind("blue", "She wore the blue coat.", [.noun, .verb, .adjective]))
        XCTAssertNil(kind("wear", "Wear it."))
        XCTAssertNil(kind("wear", "I know. Wear it."))
        XCTAssertNil(kind("wear", "Nothing here."))
        XCTAssertNil(kind("wear", "He had to, wear it."))
    }

    func testAccentsAndOldWords() throws {
        XCTAssertFalse(try words("café").isEmpty)
        XCTAssertEqual(try words("cafe"), try words("café"))
        XCTAssertEqual(try words("thou").first, "thou|pron")
        XCTAssertEqual(try words("lest"), ["lest|conj"])
    }

    func testAMadeUpWordHasNoMeaning() throws {
        for word in ["Popkin", "", "'", "zzzz", "\u{1F41B}", "aaaa-bbbb"] { XCTAssertEqual(try words(word), [], word) }
    }

    /// Finding one jumps to its line, so every line has to be findable: the first, the last and some between.
    func testEveryPartOfTheFileIsReached() throws {
        let file = try XCTUnwrap(Bundle.main.url(forResource: "Words", withExtension: "tsv"))
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        XCTAssertGreaterThan(lines.count, 90_000)
        for index in Array(stride(from: 0, to: lines.count, by: 997)) + [lines.count - 1] {
            let line = lines[index].components(separatedBy: "\t")
            XCTAssertEqual(WordDefinitions.key(line[1]), line[0])
            guard line[2] != "=" else { continue }
            XCTAssertTrue(try words(line[1]).contains("\(line[1])|\(line[2])"), line[1])
        }
    }

    func testAWordIsFoundWholeInItsSentence() throws {
        let sentence = "At the heart of his art was a cart."
        let range = try XCTUnwrap(WordDefinitions.range(of: "art", in: sentence))
        XCTAssertEqual(sentence[..<range.lowerBound], "At the heart of his ")
    }
}
