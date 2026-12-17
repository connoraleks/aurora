import XCTest
@testable import Aurora

/// Your own tags on a book: the same cases as src/domain/book-tags.test.ts.
final class BookTagsTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID(), d = UUID(), z = UUID()

    private var index: BookTags.Index {
        BookTags.Index(byEntry: [a: ["comfort read", "Beach"], b: ["beach", "cried"], c: ["Beach"], d: [], z: ["  "]])
    }

    func testATagIsOneTidyLineWithoutCommas() {
        XCTAssertEqual(BookTags.clean("  comfort \n  read "), "comfort read")
        XCTAssertEqual(BookTags.clean("one, two"), "one two")
        XCTAssertEqual(BookTags.clean(" , "), "")
    }

    func testATagHoldsTwentyFourCharactersCountedAsTheDatabaseCountsThem() {
        XCTAssertEqual(BookTags.tagMax, 24)
        XCTAssertEqual(BookTags.perBook, 10)
        XCTAssertEqual(BookTags.clean(String(repeating: "x", count: 40)).count, 24)
        XCTAssertEqual(BookTags.clean(String(repeating: "📚", count: 30)).unicodeScalars.count, 24)
        // Cut at a space leaves no space at the end.
        XCTAssertEqual(BookTags.clean(String(repeating: "x", count: 23) + " tail"), String(repeating: "x", count: 23))
    }

    func testSaysWhenWhatIsTypedIsLongerThanATagCanBe() {
        XCTAssertFalse(BookTags.tooLong(String(repeating: "x", count: 24)))
        XCTAssertTrue(BookTags.tooLong(String(repeating: "x", count: 25)))
        // Counted once tidied: stray spaces and commas don't make a tag too long.
        XCTAssertFalse(BookTags.tooLong("  " + String(repeating: "x", count: 22) + " , "))
        XCTAssertEqual(BookTags.tooLongNote, "A tag can be up to 24 characters.")
    }

    func testItIsTheSameTagWhateverItsCapitals() {
        XCTAssertEqual(BookTags.key("Beach"), BookTags.key(" beach "))
        XCTAssertNotEqual(BookTags.key("Beach"), BookTags.key("Beach read"))
    }

    func testSaysWhyATagCantGoOnABook() {
        XCTAssertEqual(BookTags.problem("  ", onBook: []), "Type a tag first.")
        XCTAssertEqual(BookTags.problem("beach", onBook: ["Beach"]), "This book already has that tag.")
        XCTAssertEqual(BookTags.problem("new", onBook: (0 ..< 10).map { "tag \($0)" }), "A book can have up to 10 tags.")
        XCTAssertNil(BookTags.problem("new", onBook: ["Beach"]))
    }

    func testYourTagsAreReadByCopyAndCountedInTheSpellingMostBooksUse() {
        XCTAssertEqual(index.byEntry, [a: ["comfort read", "Beach"], b: ["beach", "cried"], c: ["Beach"]])
        XCTAssertEqual(index.all, [
            BookTags.Count(tag: "Beach", books: 3),
            BookTags.Count(tag: "comfort read", books: 1),
            BookTags.Count(tag: "cried", books: 1),
        ])
        XCTAssertEqual(BookTags.Index.empty.all, [])
        XCTAssertEqual(index.tags(on: z), [])
    }

    func testReadsWhatTheDatabaseAnswers() {
        let read = BookTags.Index(raw: [a.uuidString.lowercased(): ["Beach"], "not an id": ["lost"]])
        XCTAssertEqual(read.byEntry, [a: ["Beach"]])
        XCTAssertEqual(read.all, [BookTags.Count(tag: "Beach", books: 1)])
    }

    func testATagShownAheadOfItsSaveCounts() {
        let next = index.setting(["Beach", "rainy day"], on: z)
        XCTAssertEqual(next.tags(on: z), ["Beach", "rainy day"])
        XCTAssertEqual(next.all.first, BookTags.Count(tag: "Beach", books: 4))
        // The last copy's tag taken off: the tag is gone from your tags.
        XCTAssertFalse(index.setting(["beach"], on: b).all.contains { $0.tag == "cried" })
    }

    func testKeepsTheSpellingYouAlreadyUse() {
        XCTAssertEqual(BookTags.knownSpelling(index.all, " beach "), "Beach")
        XCTAssertEqual(BookTags.knownSpelling(index.all, "Rainy day"), "Rainy day")
    }

    func testOffersYourTagsABookDoesntHaveNarrowedByWhatIsTyped() {
        XCTAssertEqual(BookTags.suggestions(index.all, onBook: ["beach"]), ["comfort read", "cried"])
        XCTAssertEqual(BookTags.suggestions(index.all, onBook: [], typed: "CR"), ["cried"])
        XCTAssertEqual(BookTags.suggestions(index.all, onBook: [], limit: 1), ["Beach"])
    }

    func testFiltersTheLibrary() {
        let entries = [a, b, c, z]
        XCTAssertEqual(BookTags.filter(entries, index: index, tag: "BEACH") { $0 }, [a, b, c])
        XCTAssertEqual(BookTags.filter(entries, index: index, tag: "cried") { $0 }, [b])
        XCTAssertEqual(BookTags.filter(entries, index: index, tag: nil) { $0 }.count, 4)
        XCTAssertEqual(BookTags.known("beach", in: index.all), "Beach")
        XCTAssertNil(BookTags.known("unknown", in: index.all))
        XCTAssertNil(BookTags.known(nil, in: index.all))
    }

    func testListsABooksTagsOnItsPage() {
        XCTAssertEqual(BookTags.line(["comfort read", "Beach"]), "comfort read, Beach")
        XCTAssertEqual(BookTags.line([]), "Add a tag")
    }
}
