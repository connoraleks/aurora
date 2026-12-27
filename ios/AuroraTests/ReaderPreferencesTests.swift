import XCTest
@testable import Aurora

/// The arrows beside the reader's text size (iPhone only: the reader is).
final class ReaderPreferencesTests: XCTestCase {
    func testAnArrowMovesTheTextSizeByTenPercent() {
        XCTAssertEqual(ReaderPreferences.fontSize(1, steppedBy: 1), 1.1)
        XCTAssertEqual(ReaderPreferences.fontSize(1, steppedBy: -1), 0.9)
        // Many taps in a row stay on whole tens.
        var size = 0.7
        for _ in 0 ..< 8 { size = ReaderPreferences.fontSize(size, steppedBy: 1) }
        XCTAssertEqual(size, 1.5)
        // A size the slider left a hair off a ten counts as that ten.
        XCTAssertEqual(ReaderPreferences.fontSize(1.2000000000000002, steppedBy: 1), 1.3)
    }

    func testTheArrowsStopAtTheSmallestAndLargestText() {
        XCTAssertEqual(ReaderPreferences.fontSize(0.7, steppedBy: -1), 0.7)
        XCTAssertEqual(ReaderPreferences.fontSize(2.5, steppedBy: 1), 2.5)
        XCTAssertEqual(ReaderPreferences.fontSize(2.4, steppedBy: 1), 2.5)
    }
}
