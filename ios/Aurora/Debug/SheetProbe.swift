#if DEBUG
import SwiftUI
import UIKit

/// Temporary (profile sheet audit): logs the real geometry around a view inside a sheet:
/// window and safe areas, the enclosing scroll view's offset and insets, the navigation bar,
/// the sheet's frame and detent, and every ancestor's top safe-area inset, so we can see
/// where the top inset goes missing on the iPhone Duo. Read with devicectl --console.
struct SheetProbe: UIViewRepresentable {
    let tag: String

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.probeTag = tag
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {}

    final class ProbeView: UIView {
        var probeTag = ""
        private var last = ""

        override func didMoveToWindow() {
            super.didMoveToWindow()
            schedule()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            schedule()
        }

        private func schedule() {
            for delay in [0.0, 0.7, 2.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.dump() }
            }
        }

        private func r(_ rect: CGRect) -> String {
            String(format: "(%.1f,%.1f %.1fx%.1f)", rect.minX, rect.minY, rect.width, rect.height)
        }

        private func i(_ e: UIEdgeInsets) -> String {
            String(format: "[t%.1f l%.1f b%.1f r%.1f]", e.top, e.left, e.bottom, e.right)
        }

        private func dump() {
            guard let window else { return }
            var out: [String] = []
            let scene = window.windowScene
            out.append("window=\(r(window.bounds)) wsafe=\(i(window.safeAreaInsets)) hsc=\(traitCollection.horizontalSizeClass.rawValue) vsc=\(traitCollection.verticalSizeClass.rawValue) orient=\(scene?.effectiveGeometry.interfaceOrientation.rawValue ?? -1) statusBar=\(r(scene?.statusBarManager?.statusBarFrame ?? .zero))")
            out.append("probe=\(r(convert(bounds, to: window))) psafe=\(i(safeAreaInsets))")

            var node: UIView? = superview
            while let v = node, !(v is UIScrollView) { node = v.superview }
            if let sv = node as? UIScrollView {
                out.append("scroll \(type(of: sv)) inWin=\(r(sv.superview?.convert(sv.frame, to: window) ?? .zero)) off=\(String(format: "%.1f", sv.contentOffset.y)) inset=\(i(sv.contentInset)) adj=\(i(sv.adjustedContentInset)) ssafe=\(i(sv.safeAreaInsets)) behavior=\(sv.contentInsetAdjustmentBehavior.rawValue) refresh=\(sv.refreshControl != nil) contentH=\(String(format: "%.1f", sv.contentSize.height))")
            } else {
                out.append("scroll none")
            }

            var responder: UIResponder? = self
            while let x = responder, !(x is UIViewController) { responder = x.next }
            if let vc = responder as? UIViewController {
                out.append("vc \(type(of: vc)) inWin=\(r(vc.view.convert(vc.view.bounds, to: window))) vsafe=\(i(vc.view.safeAreaInsets)) extra=\(i(vc.additionalSafeAreaInsets)) edges=\(vc.edgesForExtendedLayout.rawValue)")
                if let nav = vc.navigationController {
                    let bar = nav.navigationBar
                    out.append("nav inWin=\(r(nav.view.convert(nav.view.bounds, to: window))) navsafe=\(i(nav.view.safeAreaInsets)) bar=\(r(bar.convert(bar.bounds, to: window))) barHidden=\(nav.isNavigationBarHidden) barAlpha=\(bar.alpha) extra=\(i(nav.additionalSafeAreaInsets)) depth=\(nav.viewControllers.count)")
                }
                var top: UIViewController = vc
                while let parent = top.parent { top = parent }
                let sheet = top.sheetPresentationController
                out.append("presented \(type(of: top)) style=\(top.modalPresentationStyle.rawValue) inWin=\(r(top.view.convert(top.view.bounds, to: window))) tsafe=\(i(top.view.safeAreaInsets)) detent=\(sheet?.selectedDetentIdentifier?.rawValue ?? "nil") container=\(r(top.presentationController?.containerView?.bounds ?? .zero)) csafe=\(i(top.presentationController?.containerView?.safeAreaInsets ?? .zero)) presentedView=\(r(top.presentationController?.presentedView?.frame ?? .zero))")
            }

            // Every ancestor where the frame top or the top safe inset changes.
            var chain: [String] = []
            var prev = ""
            var a: UIView? = superview
            while let v = a {
                let f = v.convert(v.bounds, to: window)
                let key = String(format: "y%.1f h%.1f st%.1f", f.minY, f.height, v.safeAreaInsets.top)
                if key != prev { chain.append("\(String(describing: type(of: v)).prefix(40)) \(key)") }
                prev = key
                a = v.superview
            }
            out.append("chain: " + chain.joined(separator: " | "))

            let text = out.joined(separator: "\n  ")
            guard text != last else { return }
            last = text
            print("[SheetProbe:\(probeTag)] variant=\(SheetProbe.variant)\n  \(text)")
        }
    }

    /// `-sheetVariant <name>` on launch: pr86 (default), plain (no fixed clearance, like main),
    /// norefresh (plain without pull to refresh).
    static var variant: String {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-sheetVariant"), i + 1 < args.count else { return "pr86" }
        return args[i + 1]
    }
}

/// Saves a picture of the app's window to Documents/<name>.png (copy it off the phone with
/// `devicectl device copy from --domain-type appDataContainer`).
enum WindowSnapshot {
    @MainActor
    static func save(_ name: String) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first else { return }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        guard let data = image.pngData(),
              let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appending(path: "\(name).png")
        try? data.write(to: url)
        print("[SheetProbe] snapshot saved \(url.lastPathComponent) \(window.bounds.size)")
    }
}
#endif
