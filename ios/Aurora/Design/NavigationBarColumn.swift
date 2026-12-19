import SwiftUI
import UIKit

/// Lines a tab's navigation bar (its title and the search box under it) up with the page's
/// content column, so the box starts and ends where the cards do.
///
/// Why it's needed: iOS keeps the bar's contents 20pt from a plain screen edge, but right up
/// against a safe area that is wider than that. On the iPhone Duo the status column is an 84pt
/// safe area down the right edge, so the search box ran to the column while the page's cards
/// stopped 20pt short of it (the 1.3 audit: "about 30px too wide", folded and unfolded). Search
/// also centres its results in a 720pt column on a wide screen, and on a Duo half open like a
/// book it keeps them to the left pane, while the box stayed full width across the crease.
///
/// Put it on the view whose edges are the content's edges (inside its side padding). Where the
/// bar already lines up (ordinary iPhones, 20pt from each edge) nothing changes. The bar is
/// shared with the pages pushed onto the tab, so it goes back to how it was when this page
/// isn't showing.
extension View {
    func navigationBarFollowsColumn() -> some View {
        modifier(NavigationBarFollowsColumn())
    }
}

enum NavigationBarColumn {
    /// Below this a difference isn't worth moving the bar for (rounding, a point here or there).
    static let tolerance: CGFloat = 1

    /// The bar's left and right margins that put its contents over `column` (both in window
    /// coordinates), kept clear of the crease when the Duo is half open like a book. nil when
    /// the column doesn't fit inside the bar, or the bar has no width yet.
    static func margins(column: ClosedRange<CGFloat>, bar: ClosedRange<CGFloat>,
                        posture: FoldPosture = .flat) -> (left: CGFloat, right: CGFloat)? {
        guard bar.upperBound - bar.lowerBound > 0, column.upperBound > column.lowerBound else { return nil }
        var right = column.upperBound
        if case .book(let crease) = posture, crease.minX > column.lowerBound, crease.maxX < column.upperBound {
            // A full-width page (Library) runs across the crease; its box stays in the left pane.
            right = crease.minX - CreaseGutter.margin
        }
        let left = column.lowerBound - bar.lowerBound
        let trailing = bar.upperBound - right
        guard left >= 0, trailing >= 0, right > column.lowerBound else { return nil }
        return (left.rounded(), trailing.rounded())
    }
}

private struct NavigationBarFollowsColumn: ViewModifier {
    @Environment(\.foldPosture) private var posture
    @State private var column: ClosedRange<CGFloat>?
    @State private var showing = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: [CGFloat].self) { proxy in
                let frame = proxy.frame(in: .global)
                // Whole points, x only: scrolling moves y and mustn't touch the bar.
                return [frame.minX.rounded(), frame.maxX.rounded()]
            } action: { edges in
                column = edges[0] < edges[1] ? edges[0]...edges[1] : nil
            }
            .background {
                NavigationBarMarginSetter(column: showing ? column : nil, posture: posture)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            // A page pushed on top shares this bar: it gets the bar back as iOS left it.
            .onAppear { showing = true }
            .onDisappear { showing = false }
    }
}

/// Finds the tab's UINavigationBar from inside the page and sets its side margins. nil puts
/// back the margins it found.
private struct NavigationBarMarginSetter: UIViewControllerRepresentable {
    let column: ClosedRange<CGFloat>?
    let posture: FoldPosture

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.column = column
        controller.posture = posture
        controller.apply()
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.restore()
    }

    final class Controller: UIViewController {
        var column: ClosedRange<CGFloat>?
        var posture = FoldPosture.flat
        private weak var bar: UINavigationBar?
        /// How the bar was before this page changed it.
        private var original: (margins: UIEdgeInsets, fromSafeArea: Bool)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            restore()
        }

        func apply() {
            guard let column else { restore(); return }
            guard let bar = navigationController?.navigationBar, let window = bar.window else { return }
            let frame = bar.convert(bar.bounds, to: window)
            guard let margins = NavigationBarColumn.margins(column: column, bar: frame.minX...frame.maxX, posture: posture) else {
                restore()
                return
            }
            if original == nil || self.bar !== bar {
                original = (bar.layoutMargins, bar.insetsLayoutMarginsFromSafeArea)
                self.bar = bar
            }
            // Measured from the bar's own edges; the column already accounts for safe areas.
            let wanted = UIEdgeInsets(top: bar.layoutMargins.top, left: margins.left,
                                      bottom: bar.layoutMargins.bottom, right: margins.right)
            if bar.insetsLayoutMarginsFromSafeArea
                || abs(bar.layoutMargins.left - wanted.left) > NavigationBarColumn.tolerance
                || abs(bar.layoutMargins.right - wanted.right) > NavigationBarColumn.tolerance {
                bar.insetsLayoutMarginsFromSafeArea = false
                bar.layoutMargins = wanted
                bar.setNeedsLayout()
            }
        }

        func restore() {
            guard let bar, let original else { return }
            bar.insetsLayoutMarginsFromSafeArea = original.fromSafeArea
            bar.layoutMargins = original.margins
            bar.setNeedsLayout()
            self.original = nil
            self.bar = nil
        }
    }
}
