import SwiftUI

/// How a sheet closes: one action, shown as a round ✕, in the sheet's top bar or, on the
/// iPhone Duo, at the top of the sheet's side status column.
///
/// The rule (Connor, 2026-12-24): an ✕ when the menu is closing, a back arrow only when you
/// are going back to something. A sheet closes, so every sheet gets the ✕; the pages pushed
/// inside it keep iOS's own back arrow. No sheet closes with the word Done or Cancel.
///
/// Adopting it takes two lines, because a bar button has to be declared inside the sheet's
/// NavigationStack while the column button has to sit outside it (so it stays on pages
/// pushed inside the sheet):
///
///     NavigationStack {
///         Form { … }
///             .sheetCloseToolbarItem()                          // 1. the bar button
///     }
///     .sheetClose("Done", disabled: isSaving) { save() }        // 2. name, action, column
///     .followsAppTheme()
///
/// - The title is what VoiceOver and the large content viewer say: "Cancel" where closing
///   drops what the sheet was doing, "Done" where it keeps it, "Not now", "Later". It isn't
///   drawn.
/// - The bar button sits top left, across from a Save or Add on the right. A sheet with
///   nothing to confirm passes `.trailing` and gets it top right. On iOS 27 it also stops the
///   bar from minimizing on scroll, so the button doesn't scroll away.
/// - On a folded Duo a sheet covers the status column down the right edge, so `sheetClose`
///   draws the ✕ there instead: a round glass button just under the clock and battery, where
///   the reader's close and iOS's own column buttons are (lower when a Live Activity pushes
///   them down). The top bar then leaves it out, so there is one ✕, not two. A sheet that
///   starts below the status items (half height) has it at the top of its own column. Nothing
///   changes where the sheet has no column of its own: other iPhones, iPad, the Duo unfolded
///   upright, and the Duo unfolded sideways or half open (there iOS shows the sheet as a card
///   that stops short of the column).
/// - The action defaults to `dismiss`. Pass one when closing does more (Settings saves
///   unsaved profile edits, so nothing is lost) or closing must undo something.
/// - `disabled` greys out both buttons. It doesn't block swipe-down; a sheet that must not
///   close mid-task still adds `.interactiveDismissDisabled(…)` itself.
/// - `unsaved` is for sheets you type in: while it is true, the ✕ and a swipe down both ask
///   "Discard what you wrote?" first (see `TypedText`). Saving closes as before. `question`
///   changes the words, and can offer Save (a sheet of settings, Customize your page).
/// - Sheets without a navigation bar can use `sheetClose` alone: it adds the column button
///   and nothing else.
extension View {
    func sheetClose(_ title: String = "Close", disabled: Bool = false,
                    unsaved: Bool? = nil, question: UnsavedQuestion = .typedText,
                    action: (() -> Void)? = nil) -> some View {
        modifier(SheetCloseColumn(title: title, disabled: disabled, unsaved: unsaved, question: question, action: action))
    }

    /// The bar button for the `sheetClose` around this sheet. Put it on the root view inside
    /// the sheet's NavigationStack. A sheet with no Save or Add in its bar passes `.trailing`,
    /// and its ✕ is on the right.
    func sheetCloseToolbarItem(_ edge: SheetCloseEdge = .leading) -> some View {
        modifier(SheetCloseBarButton(edge: edge))
    }
}

/// Which end of the sheet's top bar the ✕ is at.
enum SheetCloseEdge { case leading, trailing }

/// What `sheetClose` hands the bar button inside the NavigationStack.
struct SheetCloseConfiguration {
    var title: String
    var disabled: Bool
    var action: () -> Void
    /// The close is in the Duo's side column, so the bar leaves it out (one ✕, not two).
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

    /// Where iOS's own column buttons start on the folded Duo with nothing pushing the status
    /// items down, from the top of the window (measured; see StatusItemsEnd). Stands in until
    /// iOS says where they end, and before iOS 27.1, which doesn't say.
    static let foldedStatusItemsEnd: CGFloat = 174
    /// The status items start within this much of the top of the window, so a sheet whose top
    /// edge is lower than this doesn't reach them (a half-height sheet).
    static let statusItemsStart: CGFloat = 100
    /// From the sheet's top edge to the ✕ when nothing is above it in the column.
    static let topMargin: CGFloat = 12
    /// With the camera at the foot of the column iOS hides the clock and battery, and the
    /// reader's close goes this far from the top of the window (`ReaderRailMetrics`).
    static let cameraFootTop: CGFloat = 24

    /// From the sheet's top edge to the top of the ✕: just under the status items, as the
    /// reader's close and iOS's own column buttons are, and lower when a Live Activity pushes
    /// them down. `statusItemsEnd` is where iOS says they end, measured in the sheet;
    /// `sheetMinY` is the sheet's top edge in the window.
    static func closeTop(statusItemsEnd: CGFloat?, sheetMinY: CGFloat, cameraFoot: CGFloat = 0) -> CGFloat {
        // Turned so the camera is at the foot: no status items, the top of the column is free.
        if cameraFoot > 0 { return max(topMargin, cameraFootTop - sheetMinY) }
        // A sheet that starts below the status items has its own column to itself.
        guard sheetMinY < statusItemsStart else { return topMargin }
        return max(topMargin, statusItemsEnd ?? (foldedStatusItemsEnd - sheetMinY))
    }

    /// Whether the column has room for the ✕ under `closeTop`, clear of the foot of the sheet
    /// and of the camera when it's there. A sheet too short for it keeps the ✕ in its bar.
    static func fits(closeTop: CGFloat, side: CGFloat, sheetHeight: CGFloat, insets: EdgeInsets, cameraFoot: CGFloat = 0) -> Bool {
        closeTop + side + max(insets.bottom, 8, cameraFoot) <= sheetHeight
    }

    /// From the sheet's trailing edge to the centre of the ✕. iOS centres the clock and the
    /// column's buttons 6pt left of the window column's middle, and the rail sits on that
    /// line too (`DuoTabRailLayout.systemCenterShift`), not in the middle of the sheet's own
    /// column, which is a few points to the right of them. A folded sheet's column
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
    let disabled: Bool
    /// nil: this sheet has nothing typed to lose. true: closing asks first.
    let unsaved: Bool?
    let question: UnsavedQuestion
    let action: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.iconMetrics) private var metrics
    @State private var askingToDiscard = false
    @State private var insets = EdgeInsets()
    /// The whole sheet, its safe areas included.
    @State private var sheetSize = CGSize.zero
    /// The sheet's top and trailing edges in window points.
    @State private var sheetMinY: CGFloat = 0
    @State private var sheetMaxX: CGFloat?
    @State private var statusItems: StatusItemsEnd?
    @State private var cameraFoot: CGFloat = 0
    @State private var id = UUID()

    private var closeNow: () -> Void { action ?? { dismiss() } }

    /// What the buttons do: close, or ask first while there is typed text to lose.
    private var close: () -> Void {
        if unsaved == true {
            return { askingToDiscard = true }
        }
        return closeNow
    }

    private var closeTop: CGFloat {
        SheetCloseLayout.closeTop(statusItemsEnd: statusItems?.bottom(in: sheetSize), sheetMinY: sheetMinY, cameraFoot: cameraFoot)
    }

    private var showsColumn: Bool {
        SheetCloseLayout.showsColumnButton(insets: insets)
            && SheetCloseLayout.fits(closeTop: closeTop, side: metrics.closeHeight, sheetHeight: sheetSize.height,
                                     insets: insets, cameraFoot: cameraFoot)
    }

    func body(content: Content) -> some View {
        content
            .keepsTypedText(unsaved, asking: $askingToDiscard, question: question, discard: closeNow)
            // The space a tab's pages keep for the audiobook bar (`miniPlayer`): no bar in a sheet.
            .contentMargins(.bottom, nil, for: .scrollContent)
            // Nor the tab's cover zoom (CoverZoom.swift): a page that grows from a cover is put
            // away with a swipe down, and in a sheet that swipe closes the sheet.
            .environment(\.coverZoom, nil)
            .environment(\.sheetClose, SheetCloseConfiguration(title: title, disabled: disabled, action: close, inColumn: showsColumn))
            .onGeometryChange(for: [CGFloat].self) { proxy in
                let i = proxy.safeAreaInsets
                let frame = proxy.frame(in: .global)
                // The content stops at the safe area; the sheet's edges are beyond it.
                return [i.top, i.leading, i.bottom, i.trailing,
                        proxy.size.width + i.leading + i.trailing, proxy.size.height + i.top + i.bottom,
                        (frame.minY - i.top).rounded(), (frame.maxX + i.trailing).rounded()]
            } action: { values in
                insets = EdgeInsets(top: values[0], leading: values[1], bottom: values[2], trailing: values[3])
                sheetSize = CGSize(width: values[4], height: values[5])
                sheetMinY = values[6]
                sheetMaxX = values[7]
            }
            .tracksStatusItems($statusItems)
            .tracksCameraFoot($cameraFoot)
            // Over a friend's page, a sheet is still in your app's look: so is its text.
            .onAppear { if AppThemeStore.shared.showsPage { AppThemeStore.shared.showPage(id, tones: nil) } }
            .onDisappear { AppThemeStore.shared.hidePage(id) }
            // Over the whole sheet, safe areas included: the column is the trailing one.
            .overlay {
                ZStack(alignment: .topTrailing) {
                    Color.clear.allowsHitTesting(false)
                    if showsColumn {
                        let side = metrics.closeHeight
                        let center = SheetCloseLayout.centerFromTrailing(insets: insets, sheetMaxX: sheetMaxX,
                                                                         window: SheetCloseLayout.windowColumn())
                        SheetCloseRound(title: title, disabled: disabled, action: close)
                            // On the line the clock, the column's buttons and the rail share,
                            // just under the status items.
                            .padding(.trailing, max(0, center - side / 2))
                            .padding(.top, closeTop)
                    }
                }
                .ignoresSafeArea()
            }
    }
}

private struct SheetCloseBarButton: ViewModifier {
    let edge: SheetCloseEdge
    @Environment(\.sheetClose) private var close

    func body(content: Content) -> some View {
        if let close {
            content
                .toolbar {
                    // On the folded Duo the side column has it (Connor, 2026-12-16 and 12-24).
                    if !close.inColumn {
                        // Not `.confirmationAction` on the right: iOS fills that one with the
                        // accent color, and closing isn't the sheet's main action.
                        ToolbarItem(placement: edge == .leading ? .cancellationAction : .topBarTrailing) {
                            Button(close.title, systemImage: "xmark", action: close.action)
                                .labelStyle(.iconOnly)
                                // Ink, like iOS's own ✕ and back arrows, not the accent color.
                                .tint(Theme.ink)
                                .disabled(close.disabled)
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
    /// iOS 27 minimizes a navigation bar as you scroll down, taking the ✕ with it until you
    /// scroll back; in a sheet that's the only way out, so it stays.
    @ViewBuilder func keepsSheetBarOnScroll() -> some View {
        if #available(iOS 27.0, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
    }
}

/// The ✕ in the Duo's side column: the bar's close moved to where iOS puts its own column
/// buttons, drawn like the reader's close there (ink on round glass). It has been an ✕ over a
/// small "Done" (out of place, Connor, 2026-12-16), then the word in gold on a pill at the foot
/// of the column (out of place too, 2026-12-24).
struct SheetCloseRound: View {
    let title: String
    let disabled: Bool
    let action: () -> Void
    @Environment(\.iconMetrics) private var metrics

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: metrics.closeGlyph, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: metrics.closeHeight, height: metrics.closeHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        // A capsule as wide as it is tall: a circle.
        .modifier(RailGlass())
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: "xmark")
        }
    }
}
