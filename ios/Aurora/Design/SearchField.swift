import SwiftUI

/// The box you search in, on a page or in a sheet: a magnifier, what you type, and ✕ once you have.
/// The Library's and the book reader's are part of a bar and draw their own; a page that is all
/// search uses `.searchable`.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    /// For VoiceOver, when the prompt doesn't say what is searched for.
    var label: String?
    /// The screen's own focus, for one that opens ready to type.
    var focus: FocusState<Bool>.Binding?
    /// False in a row of a form, whose card is the box.
    var boxed = true

    var body: some View {
        if boxed { line.glassField() } else { line }
    }

    private var line: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
                // Leaves the words the room at accessibility sizes.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .modifier(Focused(focus: focus))
                .accessibilityLabel(label ?? prompt)
            ClearSearchButton(text: $text)
        }
    }

    private struct Focused: ViewModifier {
        let focus: FocusState<Bool>.Binding?

        func body(content: Content) -> some View {
            if let focus { content.focused(focus) } else { content }
        }
    }
}
