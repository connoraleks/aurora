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

    func testNoneForALinkWithinTheTabOrToSearch() {
        var way = TabReturn()
        way.followed(from: .social, to: .social)
        XCTAssertNil(way.origin)
        way.followed(from: .home, to: .search)
        XCTAssertNil(way.origin)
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
