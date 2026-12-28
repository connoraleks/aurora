import SwiftUI
import UIKit

/// Shared sizes for wide screens (iPad, the unfolded iPhone Duo), so screens agree on how
/// wide a column of cards gets instead of each picking its own number.
enum WideLayout {
    /// A single column of cards or text: readable, and centered when the window is wider.
    static let readableWidth: CGFloat = 720
    /// A column under a page's small title. The unfolded iPhone Duo draws that title at the left
    /// edge, so a centered column started further in than its own title: there it fills the
    /// width. An iPad centers the title, over a readable column.
    @MainActor static var underTitleWidth: CGFloat {
        UIDevice.current.userInterfaceIdiom == .phone ? .infinity : readableWidth
    }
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

    // readableColumn(_:) lives with the fold postures (FoldPosture.swift): on a half-open Duo
    // it keeps the column to one side of the crease.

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
    /// "Remove this note?" before something is deleted for good: one more tap, or Cancel. Every
    /// delete in the app asks this way (the website's is `AskFirst`).
    func asksFirst(_ question: String, isPresented: Binding<Bool>, confirm: String, message: String? = nil,
                   action: @escaping () -> Void) -> some View {
        screenConfirmation(question, isPresented: isPresented) {
            Button(confirm, role: .destructive, action: action)
        } message: {
            if let message { Text(message) }
        }
    }

    /// The same question about one thing out of a list (`item` is the one being asked about).
    func asksFirst<Item>(_ question: String, about item: Binding<Item?>, confirm: String, message: String? = nil,
                         action: @escaping (Item) -> Void) -> some View {
        asksFirst(question, isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
                  confirm: confirm, message: message) {
            if let chosen = item.wrappedValue { action(chosen) }
        }
    }

    /// Holding a comment, note, quote, highlight or poll opens the same menu as its ⋯, the way
    /// holding a book opens the book's. Pass the items the ⋯ shows. (The website: right-click.)
    /// `when` false: this one has no ⋯ (a single choice shows as a button instead), so no menu.
    /// A panel with its own rounded edge gives its corner and no margin, and lifts as it is.
    @ViewBuilder
    func heldMenu<Items: View>(when shown: Bool = true, corner: CGFloat = 14, margin: CGFloat = 8,
                               @ViewBuilder _ items: @escaping () -> Items) -> some View {
        if shown {
            // The blank space answers a hold too, not only the words. The lifted copy gets a
            // little room on every side so its rounded corners don't cut into the content.
            contentShape(Rectangle())
                .padding(margin)
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: corner, style: .continuous))
                .contextMenu(menuItems: items)
                .padding(-margin)
        } else {
            self
        }
    }

    /// See `ScreenConfirmation`: a centred alert from iOS 26, the action sheet before.
    func screenConfirmation<A: View, M: View>(
        _ title: String, isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M
    ) -> some View {
        modifier(ScreenConfirmation(title: title, isPresented: isPresented, actions: actions(), message: message()))
    }
}
