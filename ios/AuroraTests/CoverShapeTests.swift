import SwiftUI
import XCTest
@testable import Aurora

/// A cover's corners follow its size, so a small one in a row doesn't turn into a pill.
final class CoverShapeTests: XCTestCase {
    func testCornersAreATenthOfTheWidthUpToTen() {
        XCTAssertEqual(CoverShape.radius(forWidth: 30), 3)
        XCTAssertEqual(CoverShape.radius(forWidth: 56), 5.6, accuracy: 0.001)
        XCTAssertEqual(CoverShape.radius(forWidth: 100), 10)
        XCTAssertEqual(CoverShape.radius(forWidth: 240), 10)
    }

    /// A vote row's cover: a point just inside its corner is on the art, where 10 point corners cut it off.
    func testASmallCoverKeepsItsCorners() {
        let small = CGRect(x: 0, y: 0, width: 30, height: 45)
        XCTAssertTrue(CoverShape().path(in: small).contains(CGPoint(x: 1.5, y: 1.5)))
        let large = CGRect(x: 0, y: 0, width: 150, height: 225)
        XCTAssertFalse(CoverShape().path(in: large).contains(CGPoint(x: 1.5, y: 1.5)))
    }
}
