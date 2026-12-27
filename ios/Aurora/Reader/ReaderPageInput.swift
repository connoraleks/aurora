import UIKit

/// Whatever shows a book's or comic's pages and can turn them.
@MainActor
protocol ReaderPageTurning: AnyObject {
    /// Turns the page. False when there is no page that way.
    func accessibilityTurnPage(forward: Bool) -> Bool
    /// Shows or hides the reader's controls, like a tap in the middle of the page.
    func accessibilityShowControls()
}

/// The keys and VoiceOver actions that move through pages, the same in the book reader, the
/// comic reader and its vertical scroll.
@MainActor
enum ReaderPageInput {
    /// Arrows, Page Up and Down, Space and Shift-Space (iPad, or a keyboard paired with a phone).
    /// `rightToLeft`: a manga, whose next page is to the left.
    static func keyCommands(forward: Selector, backward: Selector, rightToLeft: Bool = false) -> [UIKeyCommand] {
        let commands = [
            UIKeyCommand(title: "Next Page", action: forward, input: rightToLeft ? UIKeyCommand.inputLeftArrow : UIKeyCommand.inputRightArrow),
            UIKeyCommand(title: "Previous Page", action: backward, input: rightToLeft ? UIKeyCommand.inputRightArrow : UIKeyCommand.inputLeftArrow),
            UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: forward),
            UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: backward),
            UIKeyCommand(input: UIKeyCommand.inputPageDown, modifierFlags: [], action: forward),
            UIKeyCommand(input: UIKeyCommand.inputPageUp, modifierFlags: [], action: backward),
            UIKeyCommand(input: " ", modifierFlags: [], action: forward),
            UIKeyCommand(input: " ", modifierFlags: .shift, action: backward),
        ]
        // The arrow keys would otherwise be taken by the system for focus movement first.
        commands.forEach { $0.wantsPriorityOverSystemBehavior = true }
        return commands
    }

    /// Page turns in VoiceOver's Actions rotor, for anyone who finds the three-finger swipe hard,
    /// and the way to the controls.
    static func accessibilityActions(_ host: ReaderPageTurning) -> [UIAccessibilityCustomAction] {
        [
            UIAccessibilityCustomAction(name: "Next page") { [weak host] _ in
                host?.accessibilityTurnPage(forward: true) ?? false
            },
            UIAccessibilityCustomAction(name: "Previous page") { [weak host] _ in
                host?.accessibilityTurnPage(forward: false) ?? false
            },
            UIAccessibilityCustomAction(name: "Show reader controls") { [weak host] _ in
                guard let host else { return false }
                host.accessibilityShowControls()
                return true
            },
        ]
    }
}
