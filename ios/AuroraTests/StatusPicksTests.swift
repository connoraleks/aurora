import XCTest
@testable import Aurora

/// A book's status shown before it is saved (`StatusPicks`, used by `ShelfModel.setStatus`).
final class StatusPicksTests: XCTestCase {
    private let book = UUID()

    func testAPickThatSavesStays() {
        var picks = StatusPicks()
        picks.picked(book, showing: "want_to_read")
        XCTAssertTrue(picks.isWaiting(book))
        XCTAssertEqual(picks.answered(book, status: "reading", saved: true), "reading")
        XCTAssertFalse(picks.isWaiting(book))
    }

    func testAPickThatFailsGoesBack() {
        var picks = StatusPicks()
        picks.picked(book, showing: "want_to_read")
        XCTAssertEqual(picks.answered(book, status: "reading", saved: false), "want_to_read")
    }

    func testTwoQuickPicksThatBothFailEndOnTheSavedStatus() {
        var picks = StatusPicks()
        picks.picked(book, showing: "want_to_read")
        // The second pick is made over the first, which is showing but was never saved.
        picks.picked(book, showing: "reading")
        XCTAssertNil(picks.answered(book, status: "reading", saved: false))
        XCTAssertEqual(picks.answered(book, status: "did_not_finish", saved: false), "want_to_read")
        XCTAssertFalse(picks.isWaiting(book))
    }

    func testAFailedPickThenOneThatSavesEndsOnTheSavedOne() {
        var picks = StatusPicks()
        picks.picked(book, showing: "want_to_read")
        picks.picked(book, showing: "reading")
        XCTAssertNil(picks.answered(book, status: "reading", saved: false))
        XCTAssertEqual(picks.answered(book, status: "did_not_finish", saved: true), "did_not_finish")
    }

    func testAnswersInTheOtherOrderEndOnTheLastSaved() {
        var picks = StatusPicks()
        picks.picked(book, showing: "want_to_read")
        picks.picked(book, showing: "reading")
        // The second pick's answer comes back first and saved; the first then fails.
        XCTAssertNil(picks.answered(book, status: "did_not_finish", saved: true))
        XCTAssertEqual(picks.answered(book, status: "reading", saved: false), "did_not_finish")
    }

    func testBooksAreKeptApart() {
        let other = UUID()
        var picks = StatusPicks()
        picks.picked(book, showing: "want_to_read")
        picks.picked(other, showing: "finished")
        XCTAssertEqual(picks.answered(other, status: "reading", saved: false), "finished")
        XCTAssertTrue(picks.isWaiting(book))
        XCTAssertNil(picks.answered(UUID(), status: "reading", saved: true))
    }
}
