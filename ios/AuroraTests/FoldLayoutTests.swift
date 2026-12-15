import SwiftUI
import XCTest
@testable import Aurora

/// Half open like a book, two-column pages split at the crease. Their gutter is computed
/// from where the page sits, so the split must never move the page: build 14 froze when a
/// second column wider than its share grew the page, the page re-centred, the gutter moved,
/// and the layout never settled.
@MainActor
final class FoldLayoutTests: XCTestCase {
    private func fittingWidth(_ view: some View, offered width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 2000)).width
    }

    func testCreaseColumnsStayAtTheOfferedWidthWhenTheSecondColumnIsTooWide() {
        let columns = CreaseColumnsLayout(leadingWidth: 420, spacing: 64) {
            Color.clear.frame(height: 10)
            Color.clear.frame(width: 500, height: 10)  // wider than the 343pt left for it
        }
        XCTAssertEqual(fittingWidth(columns, offered: 827), 827, accuracy: 0.5)

        // An HStack (the layout before the fix) grows past the offered width instead.
        let stack = HStack(spacing: 64) {
            Color.clear.frame(width: 420, height: 10)
            Color.clear.frame(width: 500, height: 10)
        }
        XCTAssertGreaterThan(fittingWidth(stack, offered: 827), 827)
    }

    func testCreaseColumnsGiveTheSecondColumnTheRest() {
        let layout = CreaseColumnsLayout(leadingWidth: 423.5, spacing: 64)
        XCTAssertEqual(layout.trailingWidth(in: 827), 339.5)
        XCTAssertEqual(layout.trailingWidth(in: 300), 0)
    }

    func testGutterIgnoresScrollingAndSubPointChanges() {
        let a = CreaseGutter.across(CGRect(x: 20, y: 154, width: 827, height: 700))
        let scrolled = CreaseGutter.across(CGRect(x: 20, y: -300.5, width: 827, height: 962))
        let rounding = CreaseGutter.across(CGRect(x: 20.333, y: 154, width: 827.333, height: 700))
        XCTAssertEqual(a, scrolled)
        XCTAssertEqual(a, rounding)

        let crease = CGRect(x: 455.5, y: 0, width: 40, height: 669)
        XCTAssertEqual(CreaseGutter(.book(crease: crease), in: a)?.leadingWidth, 423.5)
    }
}
