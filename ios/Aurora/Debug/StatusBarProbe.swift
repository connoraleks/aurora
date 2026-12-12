#if DEBUG
import SwiftUI
import UIKit

/// Temporary: logs where the system puts the status bar (the iPhone Duo uses a side column)
/// so Home's top row can be lined up with the clock. Read with devicectl --console.
struct StatusBarProbe: ViewModifier {
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
                      let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return }
                let sb = scene.statusBarManager?.statusBarFrame ?? .zero
                print("[StatusBarProbe] view=\(size) window=\(window.bounds.size) safe=\(window.safeAreaInsets) statusBar=\(sb) orientation=\(scene.effectiveGeometry.interfaceOrientation.rawValue)")
            }
        }
    }
}
#endif
