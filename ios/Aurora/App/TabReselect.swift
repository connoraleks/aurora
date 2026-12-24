import SwiftUI
import UIKit

/// Taps on the tab that's already showing. As on any iPhone app: a page opened on the tab goes
/// back to the tab's first screen, and on that first screen the page scrolls to its top. On
/// Search, already at the top, the box is ready to type.
///
/// Where the app draws the tabs itself (the Duo's rail and its Search button) or a keyboard
/// picks them, the app does all of it (`reselect`). The system tab bar goes back and scrolls
/// by itself (scrolling since iOS 18), so its taps (`systemTap`) only add the Search step.
@Observable final class TabReselect {
    /// Each goes up by one with a tap on the tab that's showing.
    private(set) var counts: [MainTabView.Tab: Int] = [:]
    private(set) var systemCounts: [MainTabView.Tab: Int] = [:]
    func reselect(_ tab: MainTabView.Tab) { counts[tab, default: 0] += 1 }
    func systemTap(_ tab: MainTabView.Tab) { systemCounts[tab, default: 0] += 1 }
    func count(_ tab: MainTabView.Tab) -> Int { counts[tab] ?? 0 }
    func systemCount(_ tab: MainTabView.Tab) -> Int { systemCounts[tab] ?? 0 }
}

extension View {
    /// The section's stack for its tab: tapped again, pages opened on it go back to the first
    /// screen. The first screen's scrolling content says `.toTopOnTabTap()`.
    func popsToRoot(on tab: MainTabView.Tab, path: Binding<NavigationPath>) -> some View {
        modifier(PopToRoot(tab: tab, path: path))
    }

    /// On what scrolls inside a tab's first screen: a tap on the tab that's showing scrolls it
    /// to the top. With `search` (the screen's `.searchable(isPresented:)`), a tap when it's
    /// there already puts the keyboard in the search box.
    func toTopOnTabTap(search: Binding<Bool>? = nil) -> some View {
        modifier(ToTopOnTabTap(search: search))
    }
}

/// The scrolling content of a tab's first screen, asked straight from the tap: a screen that's
/// covered by a pushed page doesn't get SwiftUI updates, and it has to answer there too.
@MainActor final class TabTop {
    private let markers = NSHashTable<ScrollTopMarkerView>.weakObjects()

    fileprivate func add(_ marker: ScrollTopMarkerView) { markers.add(marker) }

    /// A tap the app handles itself: back, or to the top, or (at the top) into the search box.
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
            Self.go(from: marker, atTop: marker.search.map { search in { Self.focusSearch(from: marker, otherwise: search) } })
        }
    }

    /// A tap on the system tab bar, which has gone back or started scrolling by itself: only
    /// the step iOS leaves out, the search box when the page was at its top already.
    func systemTap() {
        for marker in markers.allObjects where marker.window != nil {
            guard let search = marker.search, let page = marker.enclosingScroller,
                  marker.enclosingNavigationController.map({ $0.viewControllers.count <= 1 }) ?? true,
                  Self.isAtTop(offset: page.contentOffset.y, topInset: page.adjustedContentInset.top) else { continue }
            Self.focusSearch(from: marker, otherwise: search)
        }
    }

    /// Whether a page scrolled to `offset` is at its top, give or take a point.
    static func isAtTop(offset: CGFloat, topInset: CGFloat) -> Bool { offset <= -topInset + 1 }

    static func go(from view: UIView, atTop: (() -> Void)?) {
        guard let page = view.enclosingScroller else { return }
        if isAtTop(offset: page.contentOffset.y, topInset: page.adjustedContentInset.top) {
            atTop?()
        } else {
            glideToTop(page)
        }
    }

    /// How long the glide keeps checking where the top is, and how often.
    static let glideChecks = 24
    static let glideCheckEvery = Duration.milliseconds(50)

    /// Scrolls to the top, and follows the top if it moves on the way: from iOS 26 a title bar
    /// that tucked itself away while you scrolled down comes back as the page nears its top,
    /// and takes more room than it did when the scroll began. Aimed once, the page stopped
    /// short and its first row sat under the bar. A finger on the page ends it.
    static func glideToTop(_ page: UIScrollView) {
        let animated = !UIAccessibility.isReduceMotionEnabled
        let first = -page.adjustedContentInset.top
        page.setContentOffset(CGPoint(x: page.contentOffset.x, y: first), animated: animated)
        Task { @MainActor in
            var aim = first
            for _ in 0..<glideChecks {
                try? await Task.sleep(for: glideCheckEvery)
                guard page.window != nil, !page.isTracking, !page.isDragging else { return }
                let top = -page.adjustedContentInset.top
                guard abs(top - aim) > 0.5 else { continue }
                aim = top
                page.setContentOffset(CGPoint(x: page.contentOffset.x, y: aim), animated: animated)
            }
        }
    }

    /// Puts the keyboard in the screen's search box. The box is asked itself: the screen's own
    /// switch is already on while a search is open with the keyboard put away, so turning it
    /// on again did nothing. `otherwise` is that switch, for a screen whose box can't be found.
    static func focusSearch(from view: UIView, otherwise: () -> Void) {
        let screens = view.enclosingNavigationController?.viewControllers ?? []
        if let box = screens.lazy.compactMap(\.navigationItem.searchController?.searchBar.searchTextField).first {
            if !box.isFirstResponder { box.becomeFirstResponder() }
        } else {
            otherwise()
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
            .onChange(of: reselect?.systemCount(tab) ?? 0) { _, _ in
                if path.isEmpty { top.systemTap() }
            }
    }
}

private struct ToTopOnTabTap: ViewModifier {
    let search: Binding<Bool>?
    @Environment(\.tabTop) private var top

    func body(content: Content) -> some View {
        content.background {
            if let top {
                ScrollTopMarker(top: top, search: search.map { search in { search.wrappedValue = true } })
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct ScrollTopMarker: UIViewRepresentable {
    let top: TabTop
    let search: (() -> Void)?

    func makeUIView(context: Context) -> ScrollTopMarkerView {
        let marker = ScrollTopMarkerView()
        marker.isUserInteractionEnabled = false
        top.add(marker)
        return marker
    }

    func updateUIView(_ marker: ScrollTopMarkerView, context: Context) { marker.search = search }
}

private final class ScrollTopMarkerView: UIView {
    /// Turns the screen's search on, where it has one.
    var search: (() -> Void)?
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
