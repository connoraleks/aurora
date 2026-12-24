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
///   moves the button there instead: the same title in gold on a glass pill, at the foot of
///   the column, where the tab rail's lowest tab sits and the thumb already is. The top bar
///   then leaves it out, so there is one Done, not two. Nothing changes where the sheet has no column of its
///   own: other iPhones, iPad, the Duo unfolded upright, and the Duo unfolded sideways or
///   half open (there iOS shows the sheet as a card that stops short of the column).
/// - The action defaults to `dismiss`. Pass one when closing does more (Settings saves
///   unsaved profile edits) or a Cancel must undo something.
/// - `disabled` greys out both buttons. It doesn't block swipe-down; a sheet that must not
///   close mid-task still adds `.interactiveDismissDisabled(…)` itself.
/// - `unsaved` is for sheets you type in: while it is true, the close button and a swipe down
///   both ask "Discard what you wrote?" first (see `TypedText`). Saving closes as before.
///   `question` changes the words, and can offer Save (a sheet of settings).
/// - `look: .back` is for a sheet that opens on a list of pages (Customize your page): its
///   close is then the same round back arrow, in the same corner, as the back button of the
///   pages inside, so every page of the sheet leaves the same way. It stays in the top bar on
///   the folded Duo too, where those back buttons are; the side column has no Cancel.
/// - Sheets without a navigation bar can use `sheetClose` alone: it adds the column button
///   and nothing else.
extension View {
    func sheetClose(_ title: String = "Close", look: SheetCloseButtonLook = .word, disabled: Bool = false,
                    unsaved: Bool? = nil, question: UnsavedQuestion = .typedText,
                    action: (() -> Void)? = nil) -> some View {
        modifier(SheetCloseColumn(title: title, look: look, disabled: disabled, unsaved: unsaved, question: question, action: action))
    }

    /// The bar button for the `sheetClose` around this sheet. Put it on the root view inside
    /// the sheet's NavigationStack. A sheet whose only button is Done keeps it on the right
    /// with `placement: .confirmationAction`, as it was before.
    func sheetCloseToolbarItem(placement: ToolbarItemPlacement = .cancellationAction) -> some View {
        modifier(SheetCloseBarButton(placement: placement))
    }
}

/// The bar button's look: its title in words, or the back arrow of the pages inside the sheet.
enum SheetCloseButtonLook { case word, back }

/// What `sheetClose` hands the bar button inside the NavigationStack.
struct SheetCloseConfiguration {
    var title: String
    var look: SheetCloseButtonLook = .word
    var disabled: Bool
    var action: () -> Void
    /// The close is in the Duo's side column, so the bar leaves it out (one Done, not two).
    var inColumn = false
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

    /// The capsule's distance from the sheet's bottom edge: level with the tab rail's foot,
    /// and above the front camera when it's in that corner (see CameraFoot).
    static func bottomPadding(insets: EdgeInsets, cameraFoot: CGFloat = 0) -> CGFloat {
        max(insets.bottom, 8, cameraFoot)
    }

    /// Below this a sheet is too short to hold the button clear of the status items at
    /// the top of the column (a sheet's top would be the column's top).
    static let minimumSheetHeight: CGFloat = 120

    /// The capsule's width: the slim tab rail's, so the column reads as one stack. It used to
    /// fill the sheet's column less 6pt a side (72pt unfolded), wider than the rail and the
    /// bell and gear above it (1.3 audit).
    static func capsuleWidth(insets: EdgeInsets, metrics: IconMetrics) -> CGFloat {
        max(0, min(insets.trailing - 12, metrics.railWidth))
    }

    /// From the sheet's trailing edge to the capsule's centre. iOS centres the clock and the
    /// column's buttons 6pt left of the window column's middle, and the rail sits on that
    /// line too (`DuoTabRailLayout.systemCenterShift`); the capsule was centred in the
    /// sheet's own column instead, a few points to the right of them. A folded sheet's column
    /// is narrower than the window's (it stops short of the screen edge), so the line is found
    /// from the window: `sheetMaxX` is the sheet's trailing edge and `window` the window's
    /// width and column, all in window points. Without them, the sheet's column stands in.
    static func centerFromTrailing(insets: EdgeInsets, sheetMaxX: CGFloat?, window: (width: CGFloat, column: CGFloat)?) -> CGFloat {
        let fallback = insets.trailing / 2 + DuoTabRailLayout.systemCenterShift
        guard let sheetMaxX, let window, window.column >= DuoTabRailLayout.minimumColumn else { return fallback }
        let line = window.width - window.column / 2 - DuoTabRailLayout.systemCenterShift
        let fromEdge = sheetMaxX - line
        // Only when the line falls inside the sheet's column; otherwise the measure is off.
        return fromEdge > 0 && fromEdge < insets.trailing ? fromEdge : fallback
    }

    /// The key window's width and its trailing column, as `centerFromTrailing` wants them.
    @MainActor
    static func windowColumn() -> (width: CGFloat, column: CGFloat)? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return nil }
        let rtl = window.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let column = rtl ? window.safeAreaInsets.left : window.safeAreaInsets.right
        return (window.bounds.width, column)
    }
}

private struct SheetCloseColumn: ViewModifier {
    let title: String
    let look: SheetCloseButtonLook
    let disabled: Bool
    /// nil: this sheet has nothing typed to lose. true: closing asks first.
    let unsaved: Bool?
    let question: UnsavedQuestion
    let action: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.iconMetrics) private var metrics
    @State private var askingToDiscard = false
    @State private var insets = EdgeInsets()
    @State private var height: CGFloat = 0
    @State private var cameraFoot: CGFloat = 0
    /// The sheet's trailing edge in window points (see `SheetCloseLayout.centerFromTrailing`).
    @State private var sheetMaxX: CGFloat?
    @State private var id = UUID()

    private var closeNow: () -> Void { action ?? { dismiss() } }

    /// What the buttons do: close, or ask first while there is typed text to lose.
    private var close: () -> Void {
        if unsaved == true {
            return { askingToDiscard = true }
        }
        return closeNow
    }

    private var showsColumn: Bool {
        look == .word && SheetCloseLayout.showsColumnButton(insets: insets)
            && height + insets.top + insets.bottom >= SheetCloseLayout.minimumSheetHeight
    }

    func body(content: Content) -> some View {
        content
            .keepsTypedText(unsaved, asking: $askingToDiscard, question: question, discard: closeNow)
            // The space a tab's pages keep for the audiobook bar (`miniPlayer`): no bar in a sheet.
            .contentMargins(.bottom, nil, for: .scrollContent)
            // Nor the tab's cover zoom (CoverZoom.swift): a page that grows from a cover is put
            // away with a swipe down, and in a sheet that swipe closes the sheet.
            .environment(\.coverZoom, nil)
            .environment(\.sheetClose, SheetCloseConfiguration(title: title, look: look, disabled: disabled, action: close, inColumn: showsColumn))
            .onGeometryChange(for: [CGFloat].self) { proxy in
                let i = proxy.safeAreaInsets
                // The content stops at the safe area; the sheet's edge is the column beyond it.
                let maxX = (proxy.frame(in: .global).maxX + i.trailing).rounded()
                return [i.top, i.leading, i.bottom, i.trailing, proxy.size.height, maxX]
            } action: { values in
                insets = EdgeInsets(top: values[0], leading: values[1], bottom: values[2], trailing: values[3])
                height = values[4]
                sheetMaxX = values[5]
            }
            .tracksCameraFoot($cameraFoot)
            // Over a friend's page, a sheet is still in your app's look: so is its text.
            .onAppear { if AppThemeStore.shared.showsPage { AppThemeStore.shared.showPage(id, tones: nil) } }
            .onDisappear { AppThemeStore.shared.hidePage(id) }
            // Over the whole sheet, safe areas included: the column is the trailing one.
            .overlay {
                ZStack(alignment: .bottomTrailing) {
                    Color.clear.allowsHitTesting(false)
                    if showsColumn {
                        let width = SheetCloseLayout.capsuleWidth(insets: insets, metrics: metrics)
                        let center = SheetCloseLayout.centerFromTrailing(insets: insets, sheetMaxX: sheetMaxX,
                                                                         window: SheetCloseLayout.windowColumn())
                        SheetCloseCapsule(title: title, disabled: disabled, action: close)
                            // The rail's width (the capsule keeps 6pt a side), on the line the
                            // clock, the column's buttons and the rail share, at the rail's foot.
                            .frame(width: width + 12)
                            .padding(.trailing, max(0, center - (width + 12) / 2))
                            .padding(.bottom, SheetCloseLayout.bottomPadding(insets: insets, cameraFoot: cameraFoot))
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
                    // On the folded Duo the side column has it, within reach (Connor, 2026-12-16).
                    if !close.inColumn {
                        ToolbarItem(placement: placement) {
                            switch close.look {
                            case .word:
                                Button(close.title, action: close.action).disabled(close.disabled)
                            case .back:
                                // The system's back arrow, in its corner.
                                Button(close.title, systemImage: "chevron.backward", action: close.action)
                                    .labelStyle(.iconOnly)
                                    // The system's own back arrows aren't in the accent color.
                                    .tint(Theme.ink)
                                    .disabled(close.disabled)
                            }
                        }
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

/// How the side-column close looks. Connor (2026-12-16) found the first one, an X over a
/// small "Done" in a round pill, out of place; `.word` matches the top bar's Done/Cancel.
enum SheetCloseLook {
    /// The title in gold, like the bar button it replaces.
    case word
    /// A gold chevron: down (the sheet slides away) or back.
    case arrowDown, arrowBack

    static let current: SheetCloseLook = .word
}

/// The close button in the Duo's side column: the bar's Done/Cancel moved within reach,
/// drawn like it (gold on a glass pill).
struct SheetCloseCapsule: View {
    let title: String
    let disabled: Bool
    let action: () -> Void
    var look: SheetCloseLook = .current
    @Environment(\.iconMetrics) private var metrics

    var body: some View {
        Button(action: action) {
            label
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: metrics.closeHeight)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .modifier(RailGlass())
        .padding(.horizontal, 6)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: "xmark")
        }
    }

    @ViewBuilder private var label: some View {
        switch look {
        case .word:
            Text(title)
                // Standard keeps the bar's own Dynamic Type body; large is fixed, as the rail is.
                .font(metrics.size == .large ? .system(size: metrics.closeFont, weight: .medium) : .body.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        case .arrowDown:
            Image(systemName: "chevron.down").font(.system(size: 20, weight: .semibold))
        case .arrowBack:
            Image(systemName: "chevron.backward").font(.system(size: 20, weight: .semibold))
        }
    }
}
