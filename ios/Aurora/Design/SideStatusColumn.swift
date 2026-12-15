import SwiftUI
import UIKit

/// Where Home's top row goes on the iPhone Duo, whose status bar isn't a normal strip:
/// - Folded and unfolded sideways, the status bar is an 84pt column on the right (no top safe
///   area). Folded, the row centres on the camera at the top of the column (~48pt down), like
///   the App Store's Today title; unfolded sideways it sits level with the clock (~39pt).
/// - Unfolded upright, the status icons sit along the top-right, above an 82pt top safe area.
///   The row stays below that safe area. It used to move up level with the clock, but the
///   status icons there change width: a Live Activity or Now Playing pill (Apple TV, timers,
///   calls) pushes the clock left over the bell and photo, and iOS doesn't tell apps how wide
///   the icons are. Below the safe area nothing the system shows can cover the buttons.
/// The system only reports a 2pt status bar frame on the Duo, so these come from Connor's
/// screenshots (2026-12-12).
enum SideStatusColumn {
    struct Placement: Equatable {
        /// Where the row's centre should sit, from the top of the screen.
        var centerY: CGFloat
    }

    /// nil on ordinary devices, where the row stays put.
    @MainActor
    static func placement() -> (Placement, safeTop: CGFloat)? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return nil }
        let insets = window.safeAreaInsets
        let width = window.bounds.width
        if insets.top < 20, max(insets.left, insets.right) >= 50 {
            return (Placement(centerY: width < 600 ? 48 : 39), insets.top)
        }
        return nil
    }

    struct Sides: Equatable {
        var leading = false
        var trailing = false
    }

    /// Which sides of the window the Duo's status column takes (84pt). A sideways iPhone's
    /// Dynamic Island inset (about 60pt) doesn't count: rows there keep running to the edge.
    @MainActor
    static func sides() -> Sides {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return Sides() }
        let insets = window.safeAreaInsets
        let rtl = window.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let left = insets.left >= 70, right = insets.right >= 70
        return Sides(leading: rtl ? right : left, trailing: rtl ? left : right)
    }
}

private struct AlignsWithSideClock: ViewModifier {
    /// Where this view's top would be below the safe area without the adjustment.
    let naturalTop: CGFloat
    let height: CGFloat
    @State private var shift: CGFloat = 0

    func body(content: Content) -> some View {
        content
            // Negative when the row moves up beside the Duo's side status column.
            .padding(.top, shift)
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in
                // Read after the fold/rotation settles; the window's insets lag the size change.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    if let found = SideStatusColumn.placement() {
                        shift = found.0.centerY - height / 2 - (found.safeTop + naturalTop)
                    } else {
                        shift = 0
                    }
                }
            }
    }
}

extension View {
    /// Moves a top row of the given height so it lines up with the iPhone Duo's status bar
    /// (see SideStatusColumn). Does nothing on other devices.
    func alignsWithSideClock(naturalTop: CGFloat, height: CGFloat) -> some View {
        modifier(AlignsWithSideClock(naturalTop: naturalTop, height: height))
    }
}
