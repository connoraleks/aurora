import SwiftUI
import UIKit

extension View {
    /// Keeps `top` at the keyboard's top edge, from the top of the window; nil while there is no
    /// keyboard. It changes as the keyboard starts to move, so what gives way to it goes along.
    func tracksKeyboardTop(_ top: Binding<CGFloat?>) -> some View {
        background { KeyboardTopReader(top: top).accessibilityHidden(true) }
    }
}

enum KeyboardTop {
    /// Where a keyboard with this frame begins in a window this tall. nil when it is on its way
    /// out: below the window, or no frame at all (iOS sends that when it fades instead of sliding).
    static func find(_ frame: CGRect, windowHeight: CGFloat) -> CGFloat? {
        frame.height > 0 && frame.minY < windowHeight ? frame.minY : nil
    }
}

private struct KeyboardTopReader: UIViewRepresentable {
    @Binding var top: CGFloat?

    func makeUIView(context: Context) -> KeyboardTopView { KeyboardTopView() }

    func updateUIView(_ view: KeyboardTopView, context: Context) {
        view.changed = { if $0 != top { top = $0 } }
    }
}

private final class KeyboardTopView: UIView {
    var changed: (CGFloat?) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(moving), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        center.addObserver(self, selector: #selector(hiding), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func moving(_ note: Notification) {
        guard let window, let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        changed(KeyboardTop.find(window.convert(frame, from: window.screen.coordinateSpace), windowHeight: window.bounds.height))
    }

    @objc private func hiding() { changed(nil) }
}
