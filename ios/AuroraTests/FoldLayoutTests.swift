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

    /// Opening a long summary in the second column stretched the "On your list" card in the first,
    /// leaving a screenful of nothing between its words and its buttons.
    func testATallSecondColumnLeavesTheFirstAtItsOwnHeight() throws {
        func cardHeight(beside tall: CGFloat) throws -> CGFloat {
            var height: CGFloat = 0
            // The card's title and status, laid out as the book page does it. The Spacer is what grew:
            // in an AnyLayout inside an AnyLayout it no longer knows it's in a row.
            let card = AnyLayout(AnyLayout(HStackLayout(alignment: .top))) {
                Text("On your list")
                Spacer(minLength: 0)
                Text("Want to read")
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
            let page = ScrollView {
                PageColumns {
                    VStack { card }
                } trailing: {
                    Color.clear.frame(height: tall)
                }
            }
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 951, height: 669)
            window.rootViewController = UIHostingController(rootView: page)
            defer { window.isHidden = true }
            window.isHidden = false
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            return height
        }
        let closed = try cardHeight(beside: 10)
        XCTAssertGreaterThan(closed, 0)
        XCTAssertEqual(try cardHeight(beside: 1500), closed, accuracy: 0.5)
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
