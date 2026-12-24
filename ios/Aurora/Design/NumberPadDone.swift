import UIKit

/// The number pad has no return key, so a field that uses it (a page number, minutes, a goal)
/// could only be left by tapping somewhere else. Every such field gets a Done button above
/// the keys instead, the way iOS's own number fields do.
///
/// One listener does it for the whole app (`install`, called once at launch), so a screen
/// only has to say `.keyboardType(.numberPad)` as before.
@MainActor
enum NumberPadDone {
    /// Keyboards without a return key of their own.
    nonisolated static func needsDone(_ type: UIKeyboardType) -> Bool {
        switch type {
        case .numberPad, .decimalPad, .asciiCapableNumberPad: true
        default: false
        }
    }

    static let title = "Done"

    private static var observer: NSObjectProtocol?

    static func install() {
        guard observer == nil else { return }
        // No queue: UIKit posts this on the main thread, and the bar has to be in place before
        // the keyboard finishes coming up.
        observer = NotificationCenter.default.addObserver(forName: UITextField.textDidBeginEditingNotification, object: nil, queue: nil) { note in
            guard Thread.isMainThread, let field = note.object as? UITextField else { return }
            MainActor.assumeIsolated { _ = attach(to: field) }
        }
    }

    /// Gives the field its Done bar, once. False when it doesn't need one or already has a bar.
    @discardableResult
    static func attach(to field: UITextField) -> Bool {
        // SwiftUI gives each of its text fields a bar of its own for `.toolbar(placement: .keyboard)`,
        // empty and with no height when the screen has none: that one doesn't count.
        guard needsDone(field.keyboardType), (field.inputAccessoryView?.bounds.height ?? 0) == 0 else { return false }
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        bar.items = [
            UIBarButtonItem(systemItem: .flexibleSpace),
            // Plain, not `.done`: iOS fills that one with the accent color and writes on it in white,
            // too pale on the amber of the dark themes, and it takes no other text color.
            UIBarButtonItem(title: title, style: .plain, target: field, action: #selector(UIResponder.resignFirstResponder)),
        ]
        bar.sizeToFit()
        field.inputAccessoryView = bar
        keep(bar, on: field)
        // The keyboard is already on its way up for this field: show the bar with it.
        field.reloadInputViews()
        return true
    }

    /// SwiftUI puts its own empty bar back each time it updates the field, the first time a moment
    /// after the keyboard comes up. Done would then stay only until iOS next lays the keyboard out,
    /// so it goes straight back. The watch lives as long as the field.
    private static func keep(_ bar: UIToolbar, on field: UITextField) {
        let watch = field.observe(\.inputAccessoryView) { field, _ in
            guard Thread.isMainThread else { return }
            MainActor.assumeIsolated {
                guard needsDone(field.keyboardType), (field.inputAccessoryView?.bounds.height ?? 0) == 0 else { return }
                field.inputAccessoryView = bar
            }
        }
        objc_setAssociatedObject(field, &watchKey, watch, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private static var watchKey: UInt8 = 0
}
