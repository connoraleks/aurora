import SwiftUI
import UIKit

/// Taps on the tab that's already showing, where the app draws the tabs itself (the Duo's
/// rail and its Search button) or a keyboard picks them. As from the system tab bar: a page
/// opened on the tab goes back to the tab's first screen, and on that first screen the page
/// scrolls to its top. The system tab bar does both by itself (scrolling since iOS 18), so
/// its taps never come through here.
@Observable final class TabReselect {
    /// Goes up by one with each tap on the tab that's showing.
    private(set) var counts: [MainTabView.Tab: Int] = [:]
    func reselect(_ tab: MainTabView.Tab) { counts[tab, default: 0] += 1 }
    func count(_ tab: MainTabView.Tab) -> Int { counts[tab] ?? 0 }
}

extension View {
    /// The section's stack for its tab: tapped again, pages opened on it go back to the first
    /// screen. The first screen's scrolling content says `.toTopOnTabTap()`.
    func popsToRoot(on tab: MainTabView.Tab, path: Binding<NavigationPath>) -> some View {
        modifier(PopToRoot(tab: tab, path: path))
    }

    /// On what scrolls inside a tab's first screen: a tap on the tab that's showing scrolls it
    /// to the top. `atTop` runs instead when it's there already.
    func toTopOnTabTap(atTop: (() -> Void)? = nil) -> some View {
        modifier(ToTopOnTabTap(atTop: atTop))
    }
}

/// The scrolling content of a tab's first screen, asked straight from the tap: a screen that's
/// covered by a pushed page doesn't get SwiftUI updates, and it has to answer there too.
@MainActor final class TabTop {
    private let markers = NSHashTable<ScrollTopMarkerView>.weakObjects()

    fileprivate func add(_ marker: ScrollTopMarkerView) { markers.add(marker) }

    func go() {
        let markers = markers.allObjects
        // A page opened without the path (your stats from You, a Discover card) isn't in it,
        // so the stack itself is asked: back first, to the top with the next tap.
        if let stack = markers.lazy.compactMap(\.enclosingNavigationController).first(where: { $0.viewControllers.count > 1 }) {
            stack.popToRootViewController(animated: !UIAccessibility.isReduceMotionEnabled)
            return
        }
        // Two when the Duo is half open and Home shows a pane on each side of the crease.
        for marker in markers where marker.window != nil {
            Self.go(from: marker, atTop: marker.atTop)
        }
    }

    /// Whether a page scrolled to `offset` is at its top, give or take a point.
    static func isAtTop(offset: CGFloat, topInset: CGFloat) -> Bool { offset <= -topInset + 1 }

    static func go(from view: UIView, atTop: (() -> Void)?) {
        guard let page = view.enclosingScroller else { return }
        let top = page.adjustedContentInset.top
        if isAtTop(offset: page.contentOffset.y, topInset: top) {
            atTop?()
        } else {
            page.setContentOffset(CGPoint(x: page.contentOffset.x, y: -top), animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }
}

private struct TabTopKey: EnvironmentKey {
    static let defaultValue: TabTop? = nil
}

private extension EnvironmentValues {
    var tabTop: TabTop? {
        get { self[TabTopKey.self] }
        set { self[TabTopKey.self] = newValue }
    }
}

private struct PopToRoot: ViewModifier {
    let tab: MainTabView.Tab
    @Binding var path: NavigationPath
    @State private var top = TabTop()
    @Environment(TabReselect.self) private var reselect: TabReselect?

    func body(content: Content) -> some View {
        content
            .environment(\.tabTop, top)
            .onChange(of: reselect?.count(tab) ?? 0) { _, _ in
                if path.isEmpty { top.go() } else { path = NavigationPath() }
            }
    }
}

private struct ToTopOnTabTap: ViewModifier {
    let atTop: (() -> Void)?
    @Environment(\.tabTop) private var top

    func body(content: Content) -> some View {
        content.background {
            if let top { ScrollTopMarker(top: top, atTop: atTop).accessibilityHidden(true) }
        }
    }
}

private struct ScrollTopMarker: UIViewRepresentable {
    let top: TabTop
    let atTop: (() -> Void)?

    func makeUIView(context: Context) -> ScrollTopMarkerView {
        let marker = ScrollTopMarkerView()
        marker.isUserInteractionEnabled = false
        top.add(marker)
        return marker
    }

    func updateUIView(_ marker: ScrollTopMarkerView, context: Context) { marker.atTop = atTop }
}

private final class ScrollTopMarkerView: UIView {
    var atTop: (() -> Void)?
}

private extension UIView {
    var enclosingScroller: UIScrollView? {
        var view = superview
        while let current = view {
            if let page = current as? UIScrollView { return page }
            view = current.superview
        }
        return nil
    }

    var enclosingNavigationController: UINavigationController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController, let stack = controller.navigationController { return stack }
            responder = current.next
        }
        return nil
    }
}
