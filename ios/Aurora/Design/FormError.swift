import SwiftUI

/// Why a save failed. Each one is new, even with the same words, so the form shows it again when
/// Save fails twice.
struct FormError: Equatable {
    let id = UUID()
    let message: String

    init(_ message: String) { self.message = message }
}

/// The reason, as a section of the form. Pair it with `.showsFormError(error)` on the form, which
/// brings it into view: Save stays on screen however far down you are, and a half-height sheet has
/// little room, so without that a failed save can look like nothing happened.
struct FormErrorSection: View {
    let error: FormError?

    init(_ error: FormError?) { self.error = error }

    var body: some View {
        if let error {
            Section { Text(error.message).foregroundStyle(Theme.danger).id(FormErrorSection.anchor) }
        }
    }

    fileprivate static let anchor = "formError"
}

/// The same reason on a page built of cards instead of a form's sections, like a new comment.
struct FormErrorText: View {
    let error: FormError?

    init(_ error: FormError?) { self.error = error }

    var body: some View {
        if let error {
            Text(error.message).font(.footnote).foregroundStyle(Theme.danger).id(FormErrorSection.anchor)
        }
    }
}

extension View {
    /// Scrolls a form to its `FormErrorSection` (or `FormErrorText`) each time a save fails.
    func showsFormError(_ error: FormError?) -> some View { modifier(ShowsFormError(error: error)) }
}

private struct ShowsFormError: ViewModifier {
    let error: FormError?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: error) { _, now in
                guard now != nil else { return }
                Task {
                    // Once the reason has its row, or there is nothing to scroll to.
                    try? await Task.sleep(for: .milliseconds(100))
                    withAnimation { proxy.scrollTo(FormErrorSection.anchor, anchor: .center) }
                }
            }
        }
    }
}
