import XCTest
@testable import Aurora

/// Canceling a search goes back to the tab that opened it (SearchReturn.swift).
@MainActor final class SearchReturnTests: XCTestCase {
    func testASearchOpenedFromTheLibraryGoesBackThere() {
        var back = SearchReturn()
        back.opened(from: .shelf)
        back.showing(.search)
        XCTAssertEqual(back.tab, .shelf)
    }

    func testSearchOpenedFromItsOwnTabHasNowhereToGoBackTo() {
        var back = SearchReturn()
        back.showing(.search)
        XCTAssertNil(back.tab)
        // "Add a book" asked for while Search already shows.
        back.opened(from: .search)
        XCTAssertNil(back.tab)
    }

    func testAskingAgainFromSearchKeepsTheWayBack() {
        var back = SearchReturn()
        back.opened(from: .social)
        back.showing(.search)
        back.opened(from: .search)
        XCTAssertEqual(back.tab, .social)
    }

    func testLeavingSearchForAnyTabEndsIt() {
        var back = SearchReturn()
        back.opened(from: .shelf)
        back.showing(.search)
        back.showing(.home)
        XCTAssertNil(back.tab)
        back.showing(.search)
        XCTAssertNil(back.tab, "opened from its own tab this time")
    }
}
