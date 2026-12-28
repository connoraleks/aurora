import XCTest
@testable import Aurora

/// The arrow back to the tab a link was tapped on (TabReturn.swift).
final class TabReturnTests: XCTestCase {
    func testALinkToAnotherTabLeavesAWayBack() {
        var way = TabReturn()
        way.followed(from: .home, to: .social)
        way.showing(.social)
        XCTAssertEqual(way.origin, .home)
        way.showing(.home)
        XCTAssertNil(way.origin, "it's over once the reader leaves the tab")
    }

    func testGoingElsewhereEndsIt() {
        var way = TabReturn()
        way.followed(from: .home, to: .social)
        way.showing(.social)
        way.showing(.you)
        way.showing(.social)
        XCTAssertNil(way.origin, "Social was opened from the tab bar this time")
    }

    func testNoneForALinkWithinTheTab() {
        var way = TabReturn()
        way.followed(from: .social, to: .social)
        XCTAssertNil(way.origin)
    }

    func testASearchOpenedFromTheLibraryGoesBackThere() {
        var way = TabReturn()
        way.followed(from: .shelf, to: .search)
        way.showing(.search)
        XCTAssertEqual(way.origin, .shelf)
        // "Search everything for…" asked for again while Search shows.
        way.followed(from: .search, to: .search)
        XCTAssertEqual(way.origin, .shelf)
        way.showing(.home)
        way.showing(.search)
        XCTAssertNil(way.origin, "Search was opened from its own tab this time")
    }

    func testALinkOnTheTabItLedToStartsAgain() {
        var way = TabReturn()
        way.followed(from: .home, to: .social)
        way.showing(.social)
        way.followed(from: .social, to: .shelf)
        way.showing(.shelf)
        XCTAssertEqual(way.origin, .social)
    }
}
