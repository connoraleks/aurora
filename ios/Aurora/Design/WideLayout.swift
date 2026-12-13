import SwiftUI

/// Shared sizes for wide screens (iPad, the unfolded iPhone Duo), so screens agree on how
/// wide a column of cards gets instead of each picking its own number.
enum WideLayout {
    /// A single column of cards or text: readable, and centered when the window is wider.
    static let readableWidth: CGFloat = 720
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
