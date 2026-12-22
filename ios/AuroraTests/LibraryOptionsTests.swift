import XCTest
@testable import Aurora

/// The Library's Filter and View buttons.
final class LibraryOptionsTests: XCTestCase {
    func testFilterSaysWhatIsOn() {
        XCTAssertNil(LibraryOptions.filterName())
        XCTAssertEqual(LibraryOptions.filterName(status: "finished"), "Read")
        XCTAssertEqual(LibraryOptions.filterName(status: "finished", kind: .comics, tag: "cozy"), "Read, Comics, cozy")
        // A status this version doesn't know isn't shown as its raw name.
        XCTAssertNil(LibraryOptions.filterName(status: "someday"))
    }

    /// Every single status fits the button beside the folded Duo's search box whole.
    func testStatusesFitTheButton() {
        for status in Bookcase.statusFilters {
            let name = LibraryOptions.filterName(status: status) ?? ""
            XCTAssertEqual(LibraryOptions.short(name, limit: 14), name)
        }
        XCTAssertEqual(LibraryOptions.short("Read, Comics, cozy", limit: 14), "Read, Comics,…")
        XCTAssertEqual(LibraryOptions.short("comfort reads for winter", limit: 9), "comfort…")
    }

    /// My order leads on your own shelf; someone else's has no order of yours.
    func testShelfSorts() {
        XCTAssertEqual(LibraryOptions.sorts(ownOrder: true).map(\.label),
                       ["My order", "Recently updated", "Title", "Author", "Series", "Rating", "Date finished"])
        XCTAssertFalse(LibraryOptions.sorts(ownOrder: false).contains(.custom))
    }
}
