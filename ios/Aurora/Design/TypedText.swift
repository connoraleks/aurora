import SwiftUI
import UIKit

/// Typed text isn't thrown away without a question: with a half-written review, comment or
/// note in a sheet, a swipe down and the Cancel button both ask "Discard what you wrote?"
/// first. (The website asks before a page with typed text is left: `useUnsavedText`.)
///
/// A sheet adopts it through its close button:
///
///     .sheetClose("Cancel", unsaved: TypedText.changed(review, from: entry.review ?? ""))
enum TypedText {
    /// Whether what's typed differs from what the sheet opened with. Blank space around the
    /// words doesn't count, so a stray return isn't "something you wrote".
    static func changed(_ now: String, from start: String = "") -> Bool {
        trimmed(now) != trimmed(start)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let question = "Discard what you wrote?"
    static let confirm = "Discard"
    static let keep = "Keep writing"
}

/// What closing a sheet with something unsaved asks.
struct UnsavedQuestion {
    var title: String
    var discard: String
    var keep: String
    /// For choices rather than writing: saving is the likelier answer, so it's offered first.
    var save: (() -> Void)?

    /// A half-written review, comment or note.
    static let typedText = UnsavedQuestion(title: TypedText.question, discard: TypedText.confirm, keep: TypedText.keep)

    /// Settings changed and not saved yet.
    static func changes(save: @escaping () -> Void) -> UnsavedQuestion {
        UnsavedQuestion(title: "Save your changes?", discard: "Discard", keep: "Keep editing", save: save)
    }
}

extension View {
    /// `unsaved` nil leaves the sheet alone. Otherwise a swipe down is held while it is true
    /// and sets `asking`, and the question's Discard runs `discard`.
    @ViewBuilder
    func keepsTypedText(_ unsaved: Bool?, asking: Binding<Bool>, question: UnsavedQuestion = .typedText,
                        discard: @escaping () -> Void) -> some View {
        if let unsaved {
            interactiveDismissDisabled(unsaved)
                .background(DismissAttemptCatcher { if unsaved { asking.wrappedValue = true } }
                    .frame(width: 0, height: 0).accessibilityHidden(true))
                .alert(question.title, isPresented: asking) {
                    if let save = question.save { Button("Save", action: save) }
                    Button(question.discard, role: .destructive, action: discard)
                    Button(question.keep, role: .cancel) {}
                }
        } else {
            self
        }
    }
}

/// SwiftUI can hold a swipe down (`interactiveDismissDisabled`) but doesn't say that one was
/// tried. UIKit does, to the sheet's presentation delegate, so this stands in front of
/// SwiftUI's own delegate, listens for the attempt and passes everything on unchanged.
private struct DismissAttemptCatcher: UIViewRepresentable {
    let onAttempt: () -> Void

    func makeUIView(context: Context) -> CatcherView { CatcherView() }
    func updateUIView(_ view: CatcherView, context: Context) { view.onAttempt = onAttempt }

    final class CatcherView: UIView {
        var onAttempt: (() -> Void)?
        private var proxy: DismissAttemptProxy?
        private weak var presentation: UIPresentationController?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, proxy == nil, let sheet = presentedRoot,
                  let presentation = sheet.presentationController else { return }
            let proxy = DismissAttemptProxy(passingTo: presentation.delegate) { [weak self] in self?.onAttempt?() }
            presentation.delegate = proxy
            self.proxy = proxy
            self.presentation = presentation
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            // On the way out, hand the sheet back to SwiftUI's delegate.
            guard newWindow == nil, let proxy else { return }
            if presentation?.delegate === proxy { presentation?.delegate = proxy.original }
            self.proxy = nil
        }

        /// The view controller the sheet presented: the top of this view's controller chain,
        /// and only if something presented it (a pushed page has no sheet to guard).
        private var presentedRoot: UIViewController? {
            var responder: UIResponder? = self
            while let next = responder?.next {
                if let controller = next as? UIViewController {
                    var top = controller
                    while let parent = top.parent { top = parent }
                    return top.presentingViewController == nil ? nil : top
                }
                responder = next
            }
            return nil
        }
    }
}

private final class DismissAttemptProxy: NSObject, UIAdaptivePresentationControllerDelegate {
    private(set) weak var original: UIAdaptivePresentationControllerDelegate?
    private let onAttempt: () -> Void

    init(passingTo original: UIAdaptivePresentationControllerDelegate?, onAttempt: @escaping () -> Void) {
        self.original = original
        self.onAttempt = onAttempt
    }

    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        onAttempt()
        original?.presentationControllerDidAttemptToDismiss?(presentationController)
    }

    // Everything else goes to SwiftUI's delegate as if this weren't here.
    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || (original?.responds(to: selector) ?? false)
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        original
    }
}
