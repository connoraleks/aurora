import SwiftUI
import UIKit

/// The iPhone Duo puts the status bar (clock, Wi-Fi, battery) in an 84pt column on the right
/// instead of across the top, folded and unfolded (there is then no top safe area). Home's top
/// row lines up with that clock. The system only reports a 2pt status bar frame there, so the
/// clock's height comes from Connor's screenshots (2026-12-12): its centre sits about 39pt
/// down unfolded. Folded it is ~104pt down under the camera; there the row centres on the
/// camera (~48pt down) like the App Store's Today title.
enum SideStatusColumn {
    /// Where the top row's centre should sit, or nil when the status bar runs across the top as usual.
    @MainActor
    static func clockCenterY() -> CGFloat? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return nil }
        let insets = window.safeAreaInsets
        guard insets.top < 20, max(insets.left, insets.right) >= 50 else { return nil }
        // Folded, the clock sits under the camera, far down the column, and lining up with it
        // put the row too low. Like the App Store's Today title, the row centres on the
        // camera instead (~48pt down, measured from Connor's screenshot).
        return window.bounds.width < 600 ? 48 : 39
    }
}

private struct AlignsWithSideClock: ViewModifier {
    /// Where this view's top would be without the adjustment, measured from the screen top.
    let naturalTop: CGFloat
    let height: CGFloat
    @State private var extra: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.top, extra)
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in
                // Read after the fold/rotation settles; the window's insets lag the size change.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    let target = SideStatusColumn.clockCenterY().map { $0 - height / 2 - naturalTop } ?? 0
                    extra = max(0, target)
                }
            }
    }
}

extension View {
    /// Moves a top row of the given height down so its centre is level with the Duo's clock
    /// in the side status column. Does nothing where the status bar is along the top.
    func alignsWithSideClock(naturalTop: CGFloat, height: CGFloat) -> some View {
        modifier(AlignsWithSideClock(naturalTop: naturalTop, height: height))
    }
}
