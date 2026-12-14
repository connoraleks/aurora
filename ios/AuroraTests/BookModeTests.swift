import XCTest
@testable import Aurora

final class FoldDetectorTests: XCTestCase {
    private let folded = CGSize(width: 466, height: 678)
    private let unfoldedWide = CGSize(width: 951, height: 669)
    private let unfoldedUpright = CGSize(width: 669, height: 951)

    func testFoldedDuoFillingTheOuterScreen() {
        XCTAssertEqual(FoldDetector.state(window: folded, screen: folded, isPhone: true, deviceFolds: true), .folded)
        // Turned sideways, the screen may report the other way round.
        let sideways = CGSize(width: 678, height: 466)
        XCTAssertEqual(FoldDetector.state(window: sideways, screen: folded, isPhone: true, deviceFolds: true), .folded)
    }

    func testUnfoldedEitherWayUp() {
        XCTAssertEqual(FoldDetector.state(window: unfoldedWide, screen: unfoldedWide, isPhone: true, deviceFolds: false), .unfolded)
        XCTAssertEqual(FoldDetector.state(window: unfoldedUpright, screen: unfoldedUpright, isPhone: true, deviceFolds: true), .unfolded)
    }

    func testOrdinaryPhonesNeverReadAsFolded() {
        let proMax = CGSize(width: 440, height: 956)
        XCTAssertEqual(FoldDetector.state(window: proMax, screen: proMax, isPhone: true, deviceFolds: false), .unknown)
        XCTAssertEqual(FoldDetector.state(window: CGSize(width: 956, height: 440), screen: proMax, isPhone: true, deviceFolds: false), .unknown)
    }

    func testANarrowWindowBesideAnotherAppIsNotFolded() {
        let narrow = CGSize(width: 320, height: 669)
        XCTAssertEqual(FoldDetector.state(window: narrow, screen: unfoldedWide, isPhone: true, deviceFolds: true), .unknown)
    }

    func testIPadIsNeverAFoldable() {
        let ipad = CGSize(width: 1024, height: 1366)
        XCTAssertEqual(FoldDetector.state(window: ipad, screen: ipad, isPhone: false, deviceFolds: true), .unknown)
    }
}

final class BookModeTextTests: XCTestCase {
    func testPlaceListsWhatIsKnown() {
        XCTAssertEqual(
            BookModeText.place(chapter: "Chapter 14", bookPage: 211, bookPageCount: 480, percent: 44.6),
            "Chapter 14 · page 212 of 480 · 44%"
        )
        XCTAssertEqual(BookModeText.place(chapter: nil, bookPage: nil, bookPageCount: nil, percent: 0), "0%")
    }

    func testSittingSummary() {
        let start = Date(timeIntervalSince1970: 0)
        let sitting = ReadingSession(
            id: UUID(), bookId: UUID(), startedAt: start, endedAt: start.addingTimeInterval(17 * 60),
            startPercent: 44, endPercent: 47
        )
        XCTAssertEqual(BookModeText.sitting(sitting, bookPageCount: 480), "Saved · 14 pages in 17 min")
        XCTAssertEqual(BookModeText.sitting(sitting, bookPageCount: nil), "Saved · 17 min reading")
        XCTAssertEqual(BookModeText.sitting(nil, bookPageCount: 480), "Your place is saved")
    }
}
