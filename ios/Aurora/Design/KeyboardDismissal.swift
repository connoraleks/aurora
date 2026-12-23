import SwiftUI
import UIKit

/// Tap anywhere that isn't the field you're typing in and the keyboard goes away, on every
/// screen and sheet. The keyboard can cover the button you need (Continue on the sign-in
/// screen, on a small phone), and not every screen scrolls far enough to push it away.
///
/// One tap recognizer on the window does it, so screens don't each need their own. It never
/// swallows the tap: buttons, links and rows still get it.
enum KeyboardDismissal {
    /// Taps this close to the field count as taps on it (the padding of a glass field).
    static let fieldSlop: CGFloat = 16
    /// The tap is judged a moment after it lands, so a button's own action has run by then.
    static let settleDelay: TimeInterval = 0.05
    /// How long a button's "keep the keyboard" covers the tap that pressed it.
    static let keepOpenWindow: TimeInterval = 0.3

    @MainActor private(set) static var keepOpenUntil: Date = .distantPast

    /// For buttons that work on what's being typed (clear the search, go to the next sign-in
    /// step): call this in the action and the tap on the button leaves the keyboard up.
    @MainActor static func keepOpen(now: Date = Date()) {
        keepOpenUntil = now.addingTimeInterval(keepOpenWindow)
    }

    /// Whether a tap at `point` is on the field or its padding (both in window coordinates).
    static func isOnField(_ point: CGPoint, fieldFrame: CGRect) -> Bool {
        fieldFrame.insetBy(dx: -fieldSlop, dy: -fieldSlop).contains(point)
    }

    /// The rule once the tap has settled. A button may have moved the cursor to another
    /// field in the meantime (the next sign-in step), and that field keeps its keyboard.
    static func shouldDismiss(sameFieldStillFocused: Bool, now: Date, keepOpenUntil: Date) -> Bool {
        sameFieldStillFocused && now >= keepOpenUntil
    }
}

extension View {
    /// Put once at the root of the app; covers every screen and sheet in the window.
    func dismissesKeyboardOnTapOutside() -> some View {
        background(KeyboardDismissInstaller().frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

/// An empty view whose only job is to find the window and hang the tap recognizer on it.
private struct KeyboardDismissInstaller: UIViewRepresentable {
    func makeUIView(context: Context) -> InstallerView { InstallerView() }
    func updateUIView(_ view: InstallerView, context: Context) {}

    final class InstallerView: UIView {
        private let handler = KeyboardDismissTapHandler()
        private var recognizer: UITapGestureRecognizer?
        private weak var host: UIWindow?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window !== host else { return }
            if let recognizer { host?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            host = window
            guard let window else { return }
            let tap = UITapGestureRecognizer(target: handler, action: #selector(KeyboardDismissTapHandler.tapped(_:)))
            // Watch the tap, never take it: whatever was tapped still gets it.
            tap.cancelsTouchesInView = false
            tap.delaysTouchesBegan = false
            tap.delaysTouchesEnded = false
            tap.delegate = handler
            window.addGestureRecognizer(tap)
            recognizer = tap
        }
    }
}

@MainActor
private final class KeyboardDismissTapHandler: NSObject, UIGestureRecognizerDelegate {
    @objc func tapped(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let field = UIResponder.focusedTextEntry else { return }
        let point = recognizer.location(in: nil)
        let frame = field.convert(field.bounds, to: nil)
        guard !KeyboardDismissal.isOnField(point, fieldFrame: frame) else { return }
        Task { @MainActor [weak field] in
            try? await Task.sleep(nanoseconds: UInt64(KeyboardDismissal.settleDelay * 1_000_000_000))
            guard let field else { return }
            let dismiss = KeyboardDismissal.shouldDismiss(
                sameFieldStillFocused: field.isFirstResponder,
                now: Date(),
                keepOpenUntil: KeyboardDismissal.keepOpenUntil
            )
            if dismiss { field.resignFirstResponder() }
        }
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    /// Taps inside a text field (moving the cursor, its own clear button, another field)
    /// are the field's business.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view {
            if current is UITextField || current is UITextView { return false }
            view = current.superview
        }
        return true
    }
}

private extension UIResponder {
    private static weak var captured: UIResponder?

    /// The text field or editor that has the keyboard, if any. Nothing else counts: the
    /// reader's text selection also holds focus, and a stray tap must not clear it.
    static var focusedTextEntry: UIView? {
        captured = nil
        UIApplication.shared.sendAction(#selector(captureAsFirstResponder(_:)), to: nil, from: nil, for: nil)
        if let field = captured as? UITextField { return field }
        if let editor = captured as? UITextView, editor.isEditable { return editor }
        return nil
    }

    @objc private func captureAsFirstResponder(_ sender: Any?) {
        UIResponder.captured = self
    }
}

extension View {
    /// While `active` (a text field inside has the keyboard), the page scrolls until the whole of
    /// this view, its buttons included, is above the keyboard, and again as the text grows. Left
    /// alone, iOS lifts only the text field, which put the keyboard over a guestbook's "Post note".
    ///
    /// The scroll view is moved directly: `ScrollViewReader.scrollTo` holds its place through the
    /// keyboard closing, which slid the page down as it went.
    func staysAboveKeyboard(while active: Bool) -> some View {
        background { KeyboardClearance(active: active).accessibilityHidden(true) }
    }
}

private struct KeyboardClearance: UIViewRepresentable {
    let active: Bool

    func makeUIView(context: Context) -> KeyboardClearanceView { KeyboardClearanceView() }

    func updateUIView(_ view: KeyboardClearanceView, context: Context) { view.active = active }
}

private final class KeyboardClearanceView: UIView {
    private static let gap: CGFloat = 12
    var active = false { didSet { if active, !oldValue { clear() } } }
    /// Where the keyboard is, in screen coordinates, while it's up.
    private var keyboard: CGRect?

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(shown), name: UIResponder.keyboardDidShowNotification, object: nil)
        center.addObserver(self, selector: #selector(hiding), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func shown(_ note: Notification) {
        keyboard = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        clear()
    }

    @objc private func hiding() { keyboard = nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        clear()
    }

    /// Waits a turn, so the page has its new height when the text just grew a line.
    private func clear() {
        guard active, keyboard != nil else { return }
        DispatchQueue.main.async { [weak self] in self?.scrollClear() }
    }

    private func scrollClear() {
        guard active, let keyboard, let window, let scrollView = enclosingScrollView else { return }
        let top = window.convert(keyboard, from: window.screen.coordinateSpace).minY
        let hidden = convert(bounds, to: window).maxY + Self.gap - top
        guard hidden > 0.5 else { return }
        // No further than the page's end, counting the room the keyboard takes at the bottom.
        let covered = scrollView.convert(scrollView.bounds, to: window).maxY - top
        let end = scrollView.contentSize.height + max(scrollView.adjustedContentInset.bottom, covered) - scrollView.bounds.height
        let y = min(scrollView.contentOffset.y + hidden, max(end, scrollView.contentOffset.y))
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private var enclosingScrollView: UIScrollView? {
        var view = superview
        while let current = view {
            if let scrollView = current as? UIScrollView { return scrollView }
            view = current.superview
        }
        return nil
    }
}
