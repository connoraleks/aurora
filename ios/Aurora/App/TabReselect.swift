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
    /// screen. The first screen's scrolling content says `.toTopOnTabTap()`. A book's page
    /// opened on it grows from the cover that was tapped (CoverZoom.swift), and its pages can
    /// open others from code (OpensPage.swift).
    func popsToRoot(on tab: MainTabView.Tab, path: Binding<NavigationPath>) -> some View {
        modifier(PopToRoot(tab: tab, path: path)).coverZoomScope()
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
        // A page opened without the path (a book's chapters) isn't in it,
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

    /// Scrolls to the top with the title bar back at its full height, as iOS does for a tap on
    /// the top of the screen: a bar that tucked itself away while you scrolled down comes back
    /// first, then the page glides, following the top if it still moves. A finger on the page
    /// ends it.
    static func glideToTop(_ page: UIScrollView) {
        glides[ObjectIdentifier(page)]?.stop()
        let glide = TopGlide(page: page, animated: !UIAccessibility.isReduceMotionEnabled) { glides[ObjectIdentifier(page)] = nil }
        glides[ObjectIdentifier(page)] = glide
        glide.begin()
    }

    /// The glides under way, one a page (a second tap replaces the first).
    private static var glides: [ObjectIdentifier: TopGlide] = [:]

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
    /// The pages open on this tab, kept for the next launch (LastPlace).
    @SceneStorage private var savedPages: Data?
    @State private var lookedForPages = false
    @Environment(\.lastPlaceOwner) private var placeOwner
    @Environment(DeepLinks.self) private var links: DeepLinks?

    init(tab: MainTabView.Tab, path: Binding<NavigationPath>) {
        self.tab = tab
        _path = path
        _savedPages = SceneStorage(LastPlace.pathKey(tab))
    }

    func body(content: Content) -> some View {
        content
            .environment(\.tabTop, top)
            .environment(\.pagePath, $path)
            // The first time the tab shows after a launch: the pages it had open last time.
            .onAppear {
                guard !lookedForPages else { return }
                lookedForPages = true
                guard path.isEmpty, !LastPlace.openedForSomethingElse(links, on: tab),
                      let pages = LastPlace.path(from: savedPages, owner: placeOwner) else { return }
                var atOnce = Transaction()
                atOnce.disablesAnimations = true
                withTransaction(atOnce) { path = pages }
            }
            .onChange(of: path) { _, path in
                savedPages = LastPlace.data(for: path, owner: placeOwner)
            }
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


/// One glide to the top of a page, drawn frame by frame so it can aim at a top that moves.
///
/// iOS's own animated scroll is aimed once. Aiming it again each time the title bar grew
/// restarted it from a standstill, and from a short way down the page crept up in small
/// stop-and-start steps. Here the page is placed each frame between where it started and
/// where the top is at that moment, so the motion is one curve wherever the top ends up.
///
/// A page placed this way doesn't bring back a minimized title bar (iOS 27 does that for a
/// finger or its own scroll to top), so the glide asks for the bar itself (`restoreBar`).
@MainActor
final class TopGlide {
    /// About as long as iOS takes to scroll to the top.
    static let duration: TimeInterval = 0.35
    /// After landing, the page stays on the top while the bar finishes coming back.
    static let settle: TimeInterval = 0.3

    private weak var page: UIScrollView?
    private let start: CGFloat
    private let duration: TimeInterval
    private let onEnd: () -> Void
    private var began: TimeInterval?
    private var link: CADisplayLink?
    /// Lets the title bar minimize again, as the screen had it, once the glide is over.
    private var releaseBar: (() -> Void)?

    init(page: UIScrollView, animated: Bool, onEnd: @escaping () -> Void = {}) {
        self.page = page
        self.start = page.contentOffset.y
        self.duration = animated ? Self.duration : 0
        self.onEnd = onEnd
    }

    func begin() {
        guard let page else { return }
        restoreBar(over: page)
        // Ends a fling still under way, which would pull against the glide, and undoes the
        // nudge iOS gives the page when the bar above it grows.
        page.setContentOffset(CGPoint(x: page.contentOffset.x, y: start), animated: false)
        // Reduce Motion: there at once, then kept there like any other glide.
        if duration == 0 { _ = step(now: CACurrentMediaTime()) }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        guard link != nil else { return }
        link?.invalidate()
        link = nil
        releaseBar?()
        releaseBar = nil
        onEnd()
    }

    /// Brings a minimized title bar back to its full height, before the page moves: told not to
    /// minimize, it grows at once, and the glide then aims at the page's real top.
    private func restoreBar(over page: UIScrollView) {
        guard #available(iOS 27.0, *), let item = page.enclosingNavigationController?.topViewController?.navigationItem else { return }
        let usual = item.navigationBarMinimization.minimizationBehavior
        guard usual != .never else { return }
        item.navigationBarMinimization.minimizationBehavior = .never
        releaseBar = { [weak item] in item?.navigationBarMinimization.minimizationBehavior = usual }
        page.window?.layoutIfNeeded()
    }

    @objc private func tick(_ link: CADisplayLink) {
        if !step(now: link.timestamp) { stop() }
    }

    /// Places the page for this moment. False once the glide is over: it landed and settled,
    /// the page went away, or a finger took over.
    func step(now: TimeInterval) -> Bool {
        guard let page, page.window != nil, !page.isTracking, !page.isDragging else { return false }
        let began = began ?? now
        self.began = began
        let elapsed = now - began
        let top = -page.adjustedContentInset.top
        let y = Self.position(from: start, to: top, progress: duration > 0 ? elapsed / duration : 1)
        if abs(page.contentOffset.y - y) > 0.1 {
            page.setContentOffset(CGPoint(x: page.contentOffset.x, y: y), animated: false)
        }
        return elapsed < duration + Self.settle
    }

    /// Where the page is `progress` (0 to 1) of the way through: slow, fast, slow.
    nonisolated static func position(from start: CGFloat, to top: CGFloat, progress: Double) -> CGFloat {
        let t = min(1, max(0, progress))
        let eased = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        return start + (top - start) * eased
    }
}
