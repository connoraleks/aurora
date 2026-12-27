import SwiftUI
import UIKit

/// The iPhone Duo's side column beside a sheet, and when a sheet's rows may use it.
///
/// Folded, a sheet covers the status column but keeps it as a trailing safe area from top to
/// bottom, so a Form stops 76pt short of the sheet's edge. Open halfway, the sheet starts below
/// the camera, clock and battery, and all it has there is its ✕, level with the title. Rows
/// start under the title and scroll away behind it, so that room was empty (Connor,
/// 2026-12-27: "We can probably take up the whole width when that menu opens"). Pulled all the
/// way up, the clock, battery and ✕ are beside the rows, which keep out as before.
enum SideColumnRoom {
    /// The most of the window's height a sheet can take and still start below the status items,
    /// with a Live Activity above them too (they end 264 of 678pt down). Half height is 0.58.
    static let halfHeight: CGFloat = 0.6

    /// Whether the column beside this sheet is empty below its title. `insets` are the sheet's
    /// own; the heights are the whole sheet's and the window's.
    static func isEmpty(insets: EdgeInsets, sheetHeight: CGFloat, windowHeight: CGFloat,
                        idiom: UIUserInterfaceIdiom = UIDevice.current.userInterfaceIdiom) -> Bool {
        SheetCloseLayout.showsColumnButton(insets: insets, idiom: idiom)
            && windowHeight > 0 && sheetHeight > 0
            && sheetHeight <= windowHeight * halfHeight
    }
}

extension View {
    /// Lets a sheet's Form or List run the sheet's full width while it is open halfway on the
    /// folded Duo. Put it on the Form, inside the sheet's NavigationStack, on a page with
    /// nothing but the ✕ in the column. Changes nothing anywhere else.
    func fillsSideColumnAtHalfHeight() -> some View {
        modifier(FillsSideColumnAtHalfHeight())
    }
}

private struct FillsSideColumnAtHalfHeight: ViewModifier {
    private struct Reading: Equatable {
        var height: CGFloat
        var insets: EdgeInsets
    }

    @State private var isEmpty = false
    @State private var hasRead = false

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(.container, edges: isEmpty ? .trailing : [])
            // Outside the line above, so what it reads doesn't change with it.
            .onGeometryChange(for: Reading.self) { proxy in
                Reading(height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom,
                        insets: proxy.safeAreaInsets)
            } action: { sheet in
                let now = SideColumnRoom.isEmpty(insets: sheet.insets, sheetHeight: sheet.height,
                                                 windowHeight: Self.windowHeight)
                // At once as the sheet opens; as it's dragged between its heights, the rows glide.
                if hasRead, now != isEmpty { Motion.run { isEmpty = now } } else { isEmpty = now }
                hasRead = true
            }
    }

    @MainActor private static var windowHeight: CGFloat {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        return windows.first?.bounds.height ?? 0
    }
}
