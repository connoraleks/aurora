import SwiftUI

/// How a sheet closes: one action, shown as a round ✕ in the sheet's top bar. On the folded
/// iPhone Duo iOS puts that button in the sheet's side column by itself.
///
/// The rule (Connor, 2026-12-24): an ✕ when the menu is closing, a back arrow only when you
/// are going back to something. A sheet closes, so every sheet gets the ✕; the pages pushed
/// inside it keep iOS's own back arrow. No sheet closes with the word Done or Cancel.
///
/// Adopting it takes two lines, the button inside the sheet's NavigationStack and what it does
/// outside it (so a sheet can hand its action to a root view of another type):
///
///     NavigationStack {
///         Form { … }
///             .sheetCloseToolbarItem()                          // 1. the bar button
///     }
///     .sheetClose("Done", disabled: isSaving) { save() }        // 2. name, action
///     .followsAppTheme()
///
/// - The title is what VoiceOver says: "Cancel" where closing drops what the sheet was doing,
///   "Done" where it keeps it, "Not now", "Later". It isn't drawn.
/// - The bar button sits top left, across from a Save or Add on the right. A sheet with
///   nothing to confirm passes `.trailing` and gets it top right. On iOS 27 it also stops the
///   bar from minimizing on scroll, so the button doesn't scroll away.
/// - On the folded Duo a sheet covers the side column, and iOS puts the ✕ there: just under the
///   clock and battery, where the reader's close is, level with Save on a half-height sheet,
///   and clear of a Live Activity and of the camera. On a page pushed inside the sheet iOS's
///   back arrow takes that same spot. So don't draw a button there: one of our own covered the
///   back arrow (PR 437).
/// - The action defaults to `dismiss`. Pass one when closing does more (Settings saves
///   unsaved profile edits, so nothing is lost) or closing must undo something.
/// - `disabled` greys out the button. It doesn't block swipe-down; a sheet that must not
///   close mid-task still adds `.interactiveDismissDisabled(…)` itself.
/// - `unsaved` is for sheets you type in: while it is true, the ✕ and a swipe down both ask
///   "Discard what you wrote?" first (see `TypedText`). Saving closes as before. `question`
///   changes the words, and can offer Save (a sheet of settings, Customize your page).
extension View {
    func sheetClose(_ title: String = "Close", disabled: Bool = false,
                    unsaved: Bool? = nil, question: UnsavedQuestion = .typedText,
                    action: (() -> Void)? = nil) -> some View {
        modifier(SheetCloseAction(title: title, disabled: disabled, unsaved: unsaved, question: question, action: action))
    }

    /// The bar button for the `sheetClose` around this sheet. Put it on the root view inside
    /// the sheet's NavigationStack. A sheet with no Save or Add in its bar passes `.trailing`,
    /// and its ✕ is on the right. `onCard`: the sheet is filled like a card, so its bar is too.
    func sheetCloseToolbarItem(_ edge: SheetCloseEdge = .leading, onCard: Bool = false) -> some View {
        modifier(SheetCloseBarButton(edge: edge, onCard: onCard))
    }
}

/// Which end of the sheet's top bar the ✕ is at.
enum SheetCloseEdge { case leading, trailing }

/// What `sheetClose` hands the bar button inside the NavigationStack.
struct SheetCloseConfiguration {
    var title: String
    var disabled: Bool
    var action: () -> Void
}

private struct SheetCloseKey: EnvironmentKey {
    static let defaultValue: SheetCloseConfiguration? = nil
}

extension EnvironmentValues {
    var sheetClose: SheetCloseConfiguration? {
        get { self[SheetCloseKey.self] }
        set { self[SheetCloseKey.self] = newValue }
    }
}

enum SheetCloseLayout {
    /// Whether these insets are the Duo's side status column, seen from inside a sheet or a full
    /// screen cover. A sheet keeps the column in its own trailing safe area (76pt folded, a
    /// little less than the window's 84 because the sheet is inset from the screen edge), so
    /// this is the same test as the tab rail's.
    static func showsColumnButton(insets: EdgeInsets, idiom: UIUserInterfaceIdiom = UIDevice.current.userInterfaceIdiom) -> Bool {
        idiom == .phone
            && insets.trailing >= DuoTabRailLayout.minimumColumn
            && insets.leading < 20
    }
}

private struct SheetCloseAction: ViewModifier {
    let title: String
    let disabled: Bool
    /// nil: this sheet has nothing typed to lose. true: closing asks first.
    let unsaved: Bool?
    let question: UnsavedQuestion
    let action: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.readerDepth) private var readerDepth
    @Environment(\.followsAppTheme) private var followsAppTheme
    @AppStorage(AppearancePrefs.themeKey) private var picked = "system"
    @State private var askingToDiscard = false
    @State private var id = UUID()

    private var overPage: ColorScheme? {
        guard AppThemeStore.shared.showsPage, !followsAppTheme else { return nil }
        return AppThemeStore.shared.side ?? AppearancePrefs.colorScheme(for: picked) ?? DeviceScheme.shared.current
    }

    private var closeNow: () -> Void { action ?? { dismiss() } }

    /// What the button does: close, or ask first while there is typed text to lose.
    private var close: () -> Void {
        if unsaved == true {
            return { askingToDiscard = true }
        }
        return closeNow
    }

    func body(content: Content) -> some View {
        content
            .keepsTypedText(unsaved, asking: $askingToDiscard, question: question, discard: closeNow)
            // The space a tab's pages keep for the audiobook bar (`miniPlayer`): no bar in a sheet.
            .contentMargins(.bottom, nil, for: .scrollContent)
            // Nor the tab's cover zoom (CoverZoom.swift): a page that grows from a cover is put
            // away with a swipe down, and in a sheet that swipe closes the sheet.
            .environment(\.coverZoom, nil)
            // Nor its path: a page opened in a sheet goes on the sheet's own (`PageStack`).
            .environment(\.pagePath, nil)
            .environment(\.sheetClose, SheetCloseConfiguration(title: title, disabled: disabled, action: close))
            // It is on your app's page, wherever it was opened from. A sheet over a reader wears the
            // book's light or dark, which a page of your own color may not go with.
            .onPage()
            // One over a page with its own color (a friend's, a club's) would open in that page's.
            .preferredColorScheme(readerDepth > 0 ? AppThemeStore.shared.side : overPage)
            // And your theme's hue beside a light page, which doesn't pass into a sheet by itself.
            .environment(\.readerDepth, readerDepth > 0 ? readerDepth + 1 : 0)
            .environment(\.readerTone, readerDepth > 0 ? readerDepth + 1 : 0)
            // Over a friend's page, a sheet is still in your app's look: so is its text.
            .onAppear { if AppThemeStore.shared.showsPage { AppThemeStore.shared.showPage(id, tones: nil) } }
            .onDisappear { AppThemeStore.shared.hidePage(id) }
    }
}

private struct SheetCloseBarButton: ViewModifier {
    let edge: SheetCloseEdge
    let onCard: Bool
    @Environment(\.sheetClose) private var close
    @Environment(\.pageSide) private var pageSide
    private let card = SchemeOnCard()

    /// A bar draws itself in the page's traits, whatever the sheet under it says.
    private var ink: Color { onCard ? card.fixed(Theme.ink) : Theme.ink }

    func body(content: Content) -> some View {
        if let close {
            content
                .toolbar {
                    // Not `.confirmationAction` on the right: iOS fills that one with the
                    // accent color, and closing isn't the sheet's main action.
                    ToolbarItem(placement: edge == .leading ? .cancellationAction : .topBarTrailing) {
                        // A plain image, not a Label: in a Label the icon size setting does
                        // nothing. Ink, like the other toolbar icons, not the accent color; a
                        // color of our own isn't greyed out for us, so that's done here too.
                        Button(action: close.action) {
                            Image(systemName: "xmark")
                                .foregroundStyle(ink.opacity(close.disabled ? 0.35 : 1))
                                .toolbarGlyph()
                        }
                        .tint(ink)
                        .accessibilityLabel(close.title)
                        .disabled(close.disabled)
                    }
                }
                .toolbarColorScheme(onCard && pageSide != nil ? card.value : nil, for: .navigationBar)
                // The only way out of a sheet, so it stays.
                .keepsBarOnScroll()
        } else {
            content
        }
    }
}

extension View {
    /// iOS 27 minimizes a navigation bar as you scroll down, taking what's in it (a sheet's ✕, a
    /// chat's name) with it until you scroll back. Here it stays.
    @ViewBuilder func keepsBarOnScroll() -> some View {
        if #available(iOS 27.0, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
    }
}
