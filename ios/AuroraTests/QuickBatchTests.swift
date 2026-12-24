import UIKit
import XCTest
@testable import Aurora

/// Typed text that closing would lose, the Done bar over number pads, and the app icon's shortcuts.
@MainActor
final class QuickBatchTests: XCTestCase {
    // MARK: Typed text

    func testNothingTypedIsNothingToLose() {
        XCTAssertFalse(TypedText.changed(""))
        XCTAssertFalse(TypedText.changed("  \n "))
    }

    func testWordsTypedAreSomethingToLose() {
        XCTAssertTrue(TypedText.changed("Loved the ending"))
    }

    func testAnEditCountsOnlyWhenTheWordsChanged() {
        XCTAssertFalse(TypedText.changed("Loved it", from: "Loved it"))
        XCTAssertFalse(TypedText.changed("Loved it\n", from: "Loved it"))
        XCTAssertTrue(TypedText.changed("Loved it, mostly", from: "Loved it"))
        XCTAssertTrue(TypedText.changed("", from: "Loved it"))
    }

    // MARK: Done over number pads

    func testOnlyKeyboardsWithoutAReturnKeyGetDone() {
        XCTAssertTrue(NumberPadDone.needsDone(.numberPad))
        XCTAssertTrue(NumberPadDone.needsDone(.decimalPad))
        XCTAssertTrue(NumberPadDone.needsDone(.asciiCapableNumberPad))
        XCTAssertFalse(NumberPadDone.needsDone(.default))
        XCTAssertFalse(NumberPadDone.needsDone(.emailAddress))
        XCTAssertFalse(NumberPadDone.needsDone(.numbersAndPunctuation))
    }

    func testANumberFieldGetsOneDoneBar() throws {
        let field = UITextField()
        field.keyboardType = .numberPad
        XCTAssertTrue(NumberPadDone.attach(to: field))
        let bar = try XCTUnwrap(field.inputAccessoryView as? UIToolbar)
        XCTAssertEqual(bar.items?.last?.title, "Done")
        XCTAssertTrue(bar.items?.last?.target === field)
        // Asked again (the field is tapped a second time): the same bar stays.
        XCTAssertFalse(NumberPadDone.attach(to: field))
        XCTAssertTrue(field.inputAccessoryView === bar)
    }

    func testAWordFieldIsLeftAlone() {
        let field = UITextField()
        XCTAssertFalse(NumberPadDone.attach(to: field))
        XCTAssertNil(field.inputAccessoryView)
    }

    func testTheListenerGivesAFieldItsBarWhenTypingStarts() {
        NumberPadDone.install()
        let field = UITextField()
        field.keyboardType = .decimalPad
        NotificationCenter.default.post(name: UITextField.textDidBeginEditingNotification, object: field)
        XCTAssertNotNil(field.inputAccessoryView)
    }

    // MARK: App icon shortcuts

    func testEveryShortcutInInfoPlistIsOneTheAppKnows() throws {
        let items = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UIApplicationShortcutItems") as? [[String: Any]])
        let types = items.compactMap { $0["UIApplicationShortcutItemType"] as? String }
        XCTAssertEqual(types, QuickAction.allCases.map(\.rawValue))
        XCTAssertEqual(items.compactMap { $0["UIApplicationShortcutItemTitle"] as? String },
                       ["Log Progress", "Continue Reading", "Search", "Start Timer"])
    }

    func testEachShortcutHasItsPlace() {
        XCTAssertEqual(QuickAction.logProgress.route, .logProgress)
        XCTAssertEqual(QuickAction.continueReading.route, .continueReading)
        XCTAssertEqual(QuickAction.search.route, .findBook)
        XCTAssertEqual(QuickAction.startTimer.route, .startTimer)
    }

    func testHomeCarriesOutTheOnesAboutTheCurrentBook() {
        XCTAssertTrue(HomeQuickAction.handles(.logProgress))
        XCTAssertTrue(HomeQuickAction.handles(.continueReading))
        XCTAssertTrue(HomeQuickAction.handles(.startTimer))
        XCTAssertFalse(HomeQuickAction.handles(.findBook))
        XCTAssertFalse(HomeQuickAction.handles(.home))
    }

    func testATappedShortcutWaitsForTheTabs() {
        let actions = QuickActions()
        XCTAssertTrue(actions.open(UIApplicationShortcutItem(type: QuickAction.search.rawValue, localizedTitle: "Search")))
        XCTAssertEqual(actions.pending, .search)
        XCTAssertFalse(actions.open(UIApplicationShortcutItem(type: "something.else", localizedTitle: "Other")))
        XCTAssertEqual(actions.pending, .search)
    }
}
