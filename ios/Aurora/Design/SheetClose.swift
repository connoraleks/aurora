import SwiftUI

/// How a sheet closes: one title, one action, used by both the top-left bar button and,
/// on the iPhone Duo, a close button in the sheet's side status column.
///
/// Adopting it takes two lines, because a bar button has to be declared inside the sheet's
/// NavigationStack while the column button has to sit outside it (so it stays on pages
/// pushed inside the sheet):
///
///     NavigationStack {
///         Form { … }
///             .sheetCloseToolbarItem()                          // 1. the bar button
///     }
///     .sheetClose("Done", disabled: isSaving) { save() }        // 2. title, action, column
///     .followsAppTheme()
///
/// - The bar button keeps the standard top-left `.cancellationAction` placement, with the
///   same title, so ordinary iPhones and VoiceOver see what they saw before. On iOS 27 it
///   also stops the bar from minimizing on scroll, so the button doesn't scroll away.
/// - On a folded Duo a sheet covers the status column down the right edge, so `sheetClose`
///   also draws a close capsule at the foot of that column, where the tab rail's lowest tab
///   sits and the thumb already is. Nothing changes where the sheet has no column of its
///   own: other iPhones, iPad, the Duo unfolded upright, and the Duo unfolded sideways or
///   half open (there iOS shows the sheet as a card that stops short of the column).
/// - The action defaults to `dismiss`. Pass one when closing does more (Settings saves
///   unsaved profile edits) or a Cancel must undo something.
/// - `disabled` greys out both buttons. It doesn't block swipe-down; a sheet that must not
///   close mid-task still adds `.interactiveDismissDisabled(…)` itself.
/// - Sheets without a navigation bar can use `sheetClose` alone: it adds the column button
///   and nothing else.
extension View {
    func sheetClose(_ title: String = "Close", disabled: Bool = false, action: (() -> Void)? = nil) -> some View {
        modifier(SheetCloseColumn(title: title, disabled: disabled, action: action))
    }

    /// The bar button for the `sheetClose` around this sheet. Put it on the root view inside
    /// the sheet's NavigationStack. A sheet whose only button is Done keeps it on the right
    /// with `placement: .confirmationAction`, as it was before.
    func sheetCloseToolbarItem(placement: ToolbarItemPlacement = .cancellationAction) -> some View {
        modifier(SheetCloseBarButton(placement: placement))
    }
}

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
    /// The Duo's status column, seen from inside a sheet. A sheet keeps the column in its
    /// own trailing safe area (76pt folded, a little less than the window's 84 because the
    /// sheet is inset from the screen edge), so this is the same test as the tab rail's.
    static func showsColumnButton(insets: EdgeInsets, idiom: UIUserInterfaceIdiom = UIDevice.current.userInterfaceIdiom) -> Bool {
        idiom == .phone
            && insets.trailing >= DuoTabRailLayout.minimumColumn
            && insets.leading < 20
    }

    /// The capsule's distance from the sheet's bottom edge: level with the tab rail's foot.
    static func bottomPadding(insets: EdgeInsets) -> CGFloat {
        max(insets.bottom, 8)
    }

    /// Below this a sheet is too short to hold the button clear of the status items at
    /// the top of the column (a sheet's top would be the column's top).
    static let minimumSheetHeight: CGFloat = 120
}

private struct SheetCloseColumn: ViewModifier {
    let title: String
    let disabled: Bool
    let action: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var insets = EdgeInsets()
    @State private var height: CGFloat = 0

    private var close: () -> Void { action ?? { dismiss() } }

    func body(content: Content) -> some View {
        content
            .environment(\.sheetClose, SheetCloseConfiguration(title: title, disabled: disabled, action: close))
            .onGeometryChange(for: [CGFloat].self) { proxy in
                let i = proxy.safeAreaInsets
                return [i.top, i.leading, i.bottom, i.trailing, proxy.size.height]
            } action: { values in
                insets = EdgeInsets(top: values[0], leading: values[1], bottom: values[2], trailing: values[3])
                height = values[4]
            }
            // Over the whole sheet, safe areas included: the column is the trailing one.
            .overlay {
                ZStack(alignment: .bottomTrailing) {
                    Color.clear.allowsHitTesting(false)
                    if SheetCloseLayout.showsColumnButton(insets: insets),
                       height + insets.top + insets.bottom >= SheetCloseLayout.minimumSheetHeight {
                        SheetCloseCapsule(title: title, disabled: disabled, action: close)
                            // Centred in the column, at the tab rail's height.
                            .frame(width: insets.trailing)
                            .padding(.bottom, SheetCloseLayout.bottomPadding(insets: insets))
                    }
                }
                .ignoresSafeArea()
            }
    }
}

private struct SheetCloseBarButton: ViewModifier {
    let placement: ToolbarItemPlacement
    @Environment(\.sheetClose) private var close

    func body(content: Content) -> some View {
        if let close {
            content
                .toolbar {
                    ToolbarItem(placement: placement) {
                        Button(close.title, action: close.action).disabled(close.disabled)
                    }
                }
                .keepsSheetBarOnScroll()
        } else {
            content
        }
    }
}

private extension View {
    /// iOS 27 minimizes a navigation bar as you scroll down, taking Done/Cancel with it
    /// until you scroll back; in a sheet that's the only way out, so it stays.
    @ViewBuilder func keepsSheetBarOnScroll() -> some View {
        if #available(iOS 27.0, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
    }
}

/// The close button in the Duo's side column, drawn like the tab rail (DuoTabRail, slim).
/// Also the way out of the reader's folded cover screen (BookCoverScreen).
struct SheetCloseCapsule: View {
    let title: String
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: "xmark")
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .padding(4)
        .frame(width: 60)
        .modifier(RailGlass())
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: "xmark")
        }
    }
}
