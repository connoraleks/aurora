import XCTest
@testable import Aurora

/// Tapping off a text field puts the keyboard away; these are the cases where it must stay.
final class KeyboardDismissalTests: XCTestCase {
    private let field = CGRect(x: 40, y: 300, width: 300, height: 44)
    private let tap = Date(timeIntervalSinceReferenceDate: 1_000)

    func testATapOnTheFieldOrItsPaddingIsNotATapOutside() {
        XCTAssertTrue(KeyboardDismissal.isOnField(CGPoint(x: 100, y: 320), fieldFrame: field))
        // The glass field's padding, just outside the text itself.
        XCTAssertTrue(KeyboardDismissal.isOnField(CGPoint(x: 30, y: 292), fieldFrame: field))
        XCTAssertTrue(KeyboardDismissal.isOnField(CGPoint(x: 352, y: 356), fieldFrame: field))
    }

    func testATapElsewhereIsOutside() {
        XCTAssertFalse(KeyboardDismissal.isOnField(CGPoint(x: 100, y: 100), fieldFrame: field))
        XCTAssertFalse(KeyboardDismissal.isOnField(CGPoint(x: 100, y: 300 + 44 + KeyboardDismissal.fieldSlop + 1), fieldFrame: field))
    }

    func testATapOutsidePutsTheKeyboardAway() {
        XCTAssertTrue(KeyboardDismissal.shouldDismiss(sameFieldStillFocused: true, now: tap, keepOpenUntil: .distantPast))
    }

    func testAFieldTheButtonJustFocusedKeepsItsKeyboard() {
        // The button moved the cursor to another field (the next sign-in step).
        XCTAssertFalse(KeyboardDismissal.shouldDismiss(sameFieldStillFocused: false, now: tap, keepOpenUntil: .distantPast))
    }

    func testAButtonCanKeepTheKeyboardForItsOwnTap() {
        let until = tap.addingTimeInterval(KeyboardDismissal.keepOpenWindow)
        let settled = tap.addingTimeInterval(KeyboardDismissal.settleDelay)
        XCTAssertFalse(KeyboardDismissal.shouldDismiss(sameFieldStillFocused: true, now: settled, keepOpenUntil: until))
        // A later tap somewhere else is on its own again.
        XCTAssertTrue(KeyboardDismissal.shouldDismiss(sameFieldStillFocused: true, now: until.addingTimeInterval(1), keepOpenUntil: until))
    }

    func testKeepOpenCoversTheSettleDelay() {
        XCTAssertGreaterThan(KeyboardDismissal.keepOpenWindow, KeyboardDismissal.settleDelay * 2)
    }

    @MainActor func testKeepOpenSetsTheWindowFromNow() {
        KeyboardDismissal.keepOpen(now: tap)
        XCTAssertEqual(KeyboardDismissal.keepOpenUntil, tap.addingTimeInterval(KeyboardDismissal.keepOpenWindow))
    }
}
