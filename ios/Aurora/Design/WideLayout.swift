import SwiftUI

/// Shared sizes for wide screens (iPad, the unfolded iPhone Duo), so screens agree on how
/// wide a column of cards gets instead of each picking its own number.
enum WideLayout {
    /// A single column of cards or text: readable, and centered when the window is wider.
    static let readableWidth: CGFloat = 720
    /// A short form (sign in): narrower than a column of cards.
    static let formWidth: CGFloat = 520
}

/// A tab's big title is drawn at the window's left edge, which on a wide iPad sits far
/// outside the centered column below it. In a regular-width window, use the small centered
/// title instead; phones keep the large title.
private struct WideTitleInline: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    func body(content: Content) -> some View {
        content.navigationBarTitleDisplayMode(sizeClass == .regular ? .inline : .automatic)
    }
}

extension View {
    /// Small centered navigation title in regular-width windows (iPad); unchanged on phones.
    func wideTitleInline() -> some View { modifier(WideTitleInline()) }

    /// Caps the content at a readable width and centers it in a wider window. Phones are
    /// narrower than the cap, so nothing changes there.
    func readableColumn(_ width: CGFloat = WideLayout.readableWidth) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }

    /// A tall sheet: on iPad a page-size sheet instead of the short centered form card, which
    /// cut off the bottom of long forms (Log progress). Same as before on iPhone.
    @ViewBuilder func tallSheetOnPad() -> some View {
        if #available(iOS 18.0, *) {
            presentationSizing(.page)
        } else {
            self
        }
    }
}

/// A destructive confirmation opened from a menu, for a dialog attached to a whole screen.
/// From iOS 26 a confirmation dialog is a popover that points at the view it's attached to,
/// on iPhone too; with nothing better to point at, it points at whatever sits in the middle of
/// the screen (Library: another book's cover). There it's a centred alert with Cancel instead.
/// Earlier versions keep the action sheet at the bottom.
private struct ScreenConfirmation<Actions: View, Message: View>: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let actions: Actions
    let message: Message

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.alert(title, isPresented: $isPresented) {
                actions
                Button("Cancel", role: .cancel) {}
            } message: { message }
        } else {
            content.confirmationDialog(title, isPresented: $isPresented, titleVisibility: .visible) {
                actions
            } message: { message }
        }
    }
}

extension View {
    /// See `ScreenConfirmation`: a centred alert from iOS 26, the action sheet before.
    func screenConfirmation<A: View, M: View>(
        _ title: String, isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M
    ) -> some View {
        modifier(ScreenConfirmation(title: title, isPresented: isPresented, actions: actions(), message: message()))
    }
}
