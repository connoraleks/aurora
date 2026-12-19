import SwiftUI
import XCTest
@testable import Aurora

final class NavigationBarColumnTests: XCTestCase {
    /// Library on the unfolded Duo: cards 20pt in from the left edge and from the 84pt status
    /// column. The bar runs the window's width, so its right margin is 84 + 20.
    func testLinesUpWithTheCardsBesideTheSideColumn() {
        let m = NavigationBarColumn.margins(column: 20...847, bar: 0...951)
        XCTAssertEqual(m?.left, 20)
        XCTAssertEqual(m?.right, 104)
    }

    /// Search on the unfolded Duo centres its results in a 720pt column (680 inside padding).
    func testLinesUpWithACentredColumn() {
        let m = NavigationBarColumn.margins(column: 113...793, bar: 0...951)
        XCTAssertEqual(m?.left, 113)
        XCTAssertEqual(m?.right, 158)
    }

    /// Half open like a book: a full-width page's box stops short of the crease.
    func testStopsBeforeTheCrease() {
        let crease = CGRect(x: 463, y: 0, width: 24, height: 669)
        let m = NavigationBarColumn.margins(column: 20...847, bar: 0...951, posture: .book(crease: crease))
        XCTAssertEqual(m?.left, 20)
        XCTAssertEqual(m?.right, 951 - (463 - CreaseGutter.margin))
        // A column already in the left pane keeps its own edges.
        let left = NavigationBarColumn.margins(column: 20...440, bar: 0...951, posture: .book(crease: crease))
        XCTAssertEqual(left?.right, 511)
    }

    /// An ordinary iPhone: the bar already sits 20pt from each edge, and stays so.
    func testOrdinaryPhoneKeepsItsMargins() {
        let m = NavigationBarColumn.margins(column: 20...382, bar: 0...402)
        XCTAssertEqual(m?.left, 20)
        XCTAssertEqual(m?.right, 20)
    }

    func testNothingToFollowWithoutAColumnInsideTheBar() {
        XCTAssertNil(NavigationBarColumn.margins(column: 20...847, bar: 0...0))
        XCTAssertNil(NavigationBarColumn.margins(column: -10...847, bar: 0...951))
        XCTAssertNil(NavigationBarColumn.margins(column: 20...960, bar: 0...951))
    }
}
