#if DEBUG
import SwiftUI
import UIKit

/// Plays a short scripted interaction for the showcase clips (`-showcaseScript <name>`): presses
/// buttons through their accessibility actions, scrolls, and turns reader pages, so a
/// screen recording shows the app being used without anyone at the simulator.
@MainActor
enum ShowcaseDriver {
    enum Step {
        case wait(Double)
        case tap(String)
        case scroll(CGFloat, Double)
        case turnPage
    }

    /// The script named after `-showcaseScript`, if any.
    static var scriptName: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-showcaseScript"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func script(named name: String) -> [Step] {
        switch name {
        case "home":
            return [.wait(2), .scroll(1100, 3.2), .wait(1.2), .scroll(-1100, 2), .wait(1.5)]
        case "log":
            return [.wait(2.2), .tap("Log"), .wait(1.3), .tap("Page"), .wait(0.8),
                    .tap("Add 10 pages"), .wait(0.7), .tap("Add 10 pages"), .wait(1), .tap("Save"), .wait(3)]
        case "reader":
            return [.wait(2.5), .turnPage, .wait(1.5), .turnPage, .wait(1.5), .turnPage, .wait(2)]
        case "club-more":
            return [.wait(2), .scroll(620, 0.6)]
        case "discussion-more":
            return [.wait(2), .scroll(650, 0.6)]
        // The book page, further down: the cards under the header, and the bottom of the page.
        case "book-more":
            return [.wait(2.5), .scroll(600, 0.6)]
        case "book-end":
            return [.wait(2.5), .scroll(4000, 0.8)]
        default:
            return []
        }
    }

    /// SwiftUI only builds its accessibility tree for an assistive client; switch on the
    /// automation mode XCTest uses so the buttons can be found and pressed.
    static func enableAccessibility() {
        guard let handle = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let symbol = dlsym(handle, "_AXSSetAutomationEnabled") else { return }
        typealias SetEnabled = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: SetEnabled.self)(1)
    }

    static func run(_ steps: [Step]) async {
        for step in steps {
            switch step {
            case .wait(let seconds):
                try? await Task.sleep(for: .seconds(seconds))
            case .tap(let label):
                if !tap(label) {
                    var labels: [String] = []
                    for w in windows { collect(w, into: &labels, depth: 0) }
                    ShowcaseRouter.log("DRIVER no element labelled \(label); saw \(labels.prefix(60))")
                }
            case .scroll(let dy, let duration):
                scroll(by: dy, duration: duration)
            case .turnPage:
                topController()?.descendants.compactMap { $0 as? PagedReaderController }.first?.goForward()
            }
        }
    }

    // MARK: Finding things

    private static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).filter { !$0.isHidden }
    }

    private static func topController() -> UIViewController? {
        var vc = windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }

    /// The frontmost element with this label: searches the top presented screen first.
    @discardableResult
    static func tap(_ label: String) -> Bool {
        var roots: [UIView] = []
        if let top = topController()?.view { roots.append(top) }
        roots += windows.reversed()
        for root in roots {
            if let element = find(label, in: root, depth: 0) {
                return element.accessibilityActivate()
            }
        }
        return false
    }

    private static func find(_ label: String, in object: NSObject, depth: Int) -> NSObject? {
        guard depth < 60 else { return nil }
        if object.isAccessibilityElement, object.accessibilityLabel == label {
            return object
        }
        var children: [NSObject] = (object.accessibilityElements as? [NSObject]) ?? []
        if children.isEmpty {
            let count = object.accessibilityElementCount()
            if count != NSNotFound, count > 0 {
                children = (0 ..< count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
            }
        }
        if let view = object as? UIView, !view.isHidden, view.alpha > 0.01 { children += view.subviews }
        for child in children {
            if let found = find(label, in: child, depth: depth + 1) { return found }
        }
        return nil
    }

    private static func collect(_ object: NSObject, into labels: inout [String], depth: Int) {
        guard depth < 60 else { return }
        if object.isAccessibilityElement, let l = object.accessibilityLabel { labels.append(l) }
        var children: [NSObject] = (object.accessibilityElements as? [NSObject]) ?? []
        if children.isEmpty {
            let count = object.accessibilityElementCount()
            if count != NSNotFound, count > 0 { children = (0 ..< count).compactMap { object.accessibilityElement(at: $0) as? NSObject } }
        }
        if let view = object as? UIView { children += view.subviews }
        for c in children { collect(c, into: &labels, depth: depth + 1) }
    }

    private static func scroll(by dy: CGFloat, duration: Double) {
        guard let root = topController()?.view else { return }
        let scrollViews = root.allSubviews.compactMap { $0 as? UIScrollView }
            .filter { $0.window != nil && $0.contentSize.height > $0.bounds.height + 40 && !($0 is UITextView) }
        guard let scrollView = scrollViews.max(by: { $0.bounds.height * $0.bounds.width < $1.bounds.height * $1.bounds.width }) else { return }
        let maxY = scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
        let minY = -scrollView.adjustedContentInset.top
        let target = min(maxY, max(minY, scrollView.contentOffset.y + dy))
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            scrollView.contentOffset.y = target
        }
    }
}

private extension UIViewController {
    var descendants: [UIViewController] {
        [self] + children.flatMap(\.descendants) + (presentedViewController?.descendants ?? [])
    }
}

private extension UIView {
    var allSubviews: [UIView] { subviews + subviews.flatMap(\.allSubviews) }
}
#endif
