import XCTest
@testable import Aurora

/// The Library's options: what's narrowing it, and the line that says so.
final class LibraryOptionsTests: XCTestCase {
    func testFilterSaysWhatIsOn() {
        XCTAssertNil(LibraryOptions.filterName())
        XCTAssertEqual(LibraryOptions.filterName(status: "finished"), "Read")
        XCTAssertEqual(LibraryOptions.filterName(status: "finished", kind: .comics, tag: "cozy"), "Read, Comics, cozy")
        // A status this version doesn't know isn't shown as its raw name.
        XCTAssertNil(LibraryOptions.filterName(status: "someday"))
    }

    /// The line over a narrowed bookcase, in the website's words.
    func testNoteSaysWhatShows() {
        XCTAssertEqual(LibraryOptions.note(filter: "Read", shown: 7, total: 9), "Read: 7 of 9 books")
        XCTAssertEqual(LibraryOptions.note(query: " king ", filter: "Read, Comics", shown: 0, total: 52), "“king”, Read, Comics: 0 of 52 books")
        XCTAssertEqual(LibraryOptions.note(query: "king", filter: nil, shown: 1, total: 1), "“king”: 1 of 1 book")
        // Spaces alone aren't a search.
        XCTAssertEqual(LibraryOptions.note(query: "  ", filter: "Comics", shown: 5), "Comics: 5 books")
    }

    /// My order leads on your own shelf; someone else's has no order of yours.
    func testShelfSorts() {
        XCTAssertEqual(LibraryOptions.sorts(ownOrder: true).map(\.label),
                       ["My order", "Recently updated", "Title", "Author", "Series", "Rating", "Date finished"])
        XCTAssertFalse(LibraryOptions.sorts(ownOrder: false).contains(.custom))
    }
}
