import SwiftUI
import UIKit

/// Where Home's top row goes on the iPhone Duo, whose status bar isn't a normal strip:
/// - Folded and unfolded sideways, the status bar is an 84pt column on the right (no top safe
///   area). Folded, the row centres on the camera at the top of the column (~48pt down), like
///   the App Store's Today title; unfolded sideways it sits level with the clock (~39pt).
/// - Unfolded upright, the status icons sit in the top-right corner, but the top safe area is a
///   tall 82pt, which left an empty band above the row. Like the App Store there, the row moves
///   up level with the clock (~48pt down) and the photo ends ~28pt before the clock (~552pt
///   across a 669pt screen).
/// The system only reports a 2pt status bar frame on the Duo, so these come from Connor's
/// screenshots (2026-12-12).
enum SideStatusColumn {
    struct Placement: Equatable {
        /// Where the row's centre should sit, from the top of the screen.
        var centerY: CGFloat
        /// Extra room to keep clear on the trailing side (for status icons).
        var trailing: CGFloat = 0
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
        // Unfolded upright: much taller top inset than any iPhone (59-62pt) on a wide screen.
        if insets.top >= 70, width >= 600 {
            return (Placement(centerY: 48, trailing: max(0, width - 145)), insets.top)
        }
        return nil
    }
}

private struct AlignsWithSideClock: ViewModifier {
    /// Where this view's top would be below the safe area without the adjustment.
    let naturalTop: CGFloat
    let height: CGFloat
    @State private var shift: CGFloat = 0
    @State private var trailing: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.trailing, trailing)
            // Negative when the row moves up into the Duo's tall top inset.
            .padding(.top, shift)
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in
                // Read after the fold/rotation settles; the window's insets lag the size change.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    if let found = SideStatusColumn.placement() {
                        shift = found.0.centerY - height / 2 - (found.safeTop + naturalTop)
                        trailing = found.0.trailing
                    } else {
                        shift = 0
                        trailing = 0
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
