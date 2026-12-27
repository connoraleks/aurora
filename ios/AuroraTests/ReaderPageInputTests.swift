import UIKit
import XCTest
@testable import Aurora

/// The book reader, the comic reader and its vertical scroll answer the same keys and offer the
/// same VoiceOver actions.
@MainActor
final class ReaderPageInputTests: XCTestCase {
    private final class Pages: NSObject, ReaderPageTurning {
        var turns: [Bool] = []
        var controlsShown = 0
        func accessibilityTurnPage(forward: Bool) -> Bool {
            turns.append(forward)
            return forward
        }
        func accessibilityShowControls() { controlsShown += 1 }
        @objc func ahead() {}
        @objc func back() {}
    }

    private func keys(for action: Selector, rightToLeft: Bool) -> Set<String> {
        let commands = ReaderPageInput.keyCommands(forward: #selector(Pages.ahead), backward: #selector(Pages.back), rightToLeft: rightToLeft)
        XCTAssertTrue(commands.allSatisfy(\.wantsPriorityOverSystemBehavior))
        return Set(commands.filter { $0.action == action }.map { ($0.modifierFlags == .shift ? "shift " : "") + ($0.input ?? "") })
    }

    func testTheKeysThatTurnPages() {
        XCTAssertEqual(keys(for: #selector(Pages.ahead), rightToLeft: false),
                       [UIKeyCommand.inputRightArrow, UIKeyCommand.inputDownArrow, UIKeyCommand.inputPageDown, " "])
        XCTAssertEqual(keys(for: #selector(Pages.back), rightToLeft: false),
                       [UIKeyCommand.inputLeftArrow, UIKeyCommand.inputUpArrow, UIKeyCommand.inputPageUp, "shift  "])
    }

    func testAMangasNextPageIsToTheLeft() {
        XCTAssertTrue(keys(for: #selector(Pages.ahead), rightToLeft: true).contains(UIKeyCommand.inputLeftArrow))
        XCTAssertTrue(keys(for: #selector(Pages.back), rightToLeft: true).contains(UIKeyCommand.inputRightArrow))
        XCTAssertTrue(keys(for: #selector(Pages.ahead), rightToLeft: true).contains(UIKeyCommand.inputDownArrow))
    }

    func testVoiceOverActions() {
        let pages = Pages()
        let actions = ReaderPageInput.accessibilityActions(pages)
        XCTAssertEqual(actions.map(\.name), ["Next page", "Previous page", "Show reader controls"])
        XCTAssertEqual(actions.map { $0.actionHandler?($0) }, [true, false, true])
        XCTAssertEqual(pages.turns, [true, false])
        XCTAssertEqual(pages.controlsShown, 1)
    }
}
