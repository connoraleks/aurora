import SwiftUI
import XCTest
@testable import Aurora

/// The Duo's side column when a Live Activity pushes the clock and battery down: close and
/// the tools keep out from under them (Connor, 2026-12-23: the reader's X was behind the
/// battery). Sizes and region ends are the ones measured on iOS 27.2.
final class StatusItemsTests: XCTestCase {
    private let folded = CGSize(width: 466, height: 678)
    private let sideways = CGSize(width: 951, height: 669)
    private let column = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84)

    private func region(_ size: CGSize, to bottom: CGFloat) -> CGRect {
        CGRect(x: size.width - 84, y: 0, width: 84, height: bottom)
    }

    func testFindsWhereTheStatusItemsEnd() {
        XCTAssertEqual(StatusItemsEnd.find(in: [region(sideways, to: 224)], size: sideways)?.bottom, 224)
        XCTAssertEqual(StatusItemsEnd.find(in: [region(folded, to: 264.3)], size: folded)?.bottom, 265)
        // The camera is a region of its own: the lower of the two counts.
        XCTAssertEqual(StatusItemsEnd.find(in: [region(folded, to: 82), region(folded, to: 174)], size: folded)?.bottom, 174)
    }

    func testIgnoresWhatIsNotTheSideColumn() {
        XCTAssertNil(StatusItemsEnd.find(in: [], size: sideways))
        // Status bar hidden: only the camera is left.
        XCTAssertNil(StatusItemsEnd.find(in: [region(folded, to: 82)], size: folded))
        // Unfolded upright: along the top.
        let upright = CGSize(width: 669, height: 951)
        XCTAssertNil(StatusItemsEnd.find(in: [CGRect(x: 0, y: 0, width: 669, height: 82)], size: upright))
        // Something away from the right edge, or lower down it.
        XCTAssertNil(StatusItemsEnd.find(in: [CGRect(x: 100, y: 0, width: 84, height: 224)], size: sideways))
        XCTAssertNil(StatusItemsEnd.find(in: [CGRect(x: 867, y: 300, width: 84, height: 100)], size: sideways))
    }

    func testAnEndReadBeforeFoldingDoesNotCount() {
        let end = StatusItemsEnd(size: sideways, bottom: 224)
        XCTAssertEqual(end.bottom(in: sideways), 224)
        XCTAssertNil(end.bottom(in: folded))
    }

    func testCloseMovesDownWithTheStatusItems() {
        let top = { (size: CGSize, end: CGFloat?) in
            ReaderRailMetrics(insets: self.column, size: size, statusItemsEnd: end).closeTop
        }
        XCTAssertEqual(top(sideways, nil), 124)
        XCTAssertEqual(top(sideways, 124), 124)
        XCTAssertEqual(top(sideways, 224), 224)
        // Folded it already sits lower than the items end without a Live Activity.
        XCTAssertEqual(top(folded, 174), 246)
        XCTAssertEqual(top(folded, 265), 265)
        // Unfolded upright close is below the top status bar, whatever was read before.
        let upright = ReaderRailMetrics(insets: EdgeInsets(top: 82, leading: 0, bottom: 34, trailing: 0),
                                        size: CGSize(width: 669, height: 951), statusItemsEnd: 224)
        XCTAssertEqual(upright.closeTop, 94)
    }

    private func fit(_ height: CGFloat, _ closeTop: CGFloat, cover: Bool = false, tools: Int = 5) -> ReaderRailFit {
        ReaderRailFit.fit(height: height, closeTop: closeTop, coverButton: cover, switchButton: true, tools: tools)
    }

    /// Folded in book mode (close and the closed-book button above), five tools only fit
    /// closed up; four, or unfolded, fit at full size.
    func testToolsCloseUpOnlyWhenShort() {
        XCTAssertTrue(fit(678, 246, cover: true).compact)
        XCTAssertEqual(fit(678, 246, cover: true).gap, 6)
        XCTAssertFalse(fit(678, 246, cover: true, tools: 4).compact)
        XCTAssertFalse(fit(678, 246).compact)
        XCTAssertFalse(fit(669, 124).compact)
        // Unfolded with a Live Activity there's still room at full size.
        XCTAssertEqual(fit(669, 224), ReaderRailFit(closeTop: 224, toolRows: 5))
    }

    /// Whatever pushes close down, every control stays on the screen.
    func testEverythingFitsAtAnyCloseTop() {
        for height in [466, 669, 678] as [CGFloat] {
            for closeTop in stride(from: CGFloat(124), through: 300, by: 4) {
                guard height > 500 || closeTop <= 224 else { continue }
                for cover in [false, true] {
                    for tools in 1 ... 5 where height > 500 || !cover {
                        let found = fit(height, closeTop, cover: cover, tools: tools)
                        XCTAssertLessThanOrEqual(found.height(button: 48, coverButton: cover, switchButton: true), height,
                                                 "\(height) \(closeTop) \(cover) \(tools)")
                        XCTAssertGreaterThanOrEqual(found.closeTop, closeTop - ReaderRailFit.tuck)
                    }
                }
            }
        }
    }

    /// Folded in book mode under a Live Activity, the tightest real case: all five tools still
    /// have their own row.
    func testFoldedUnderALiveActivityKeepsEveryTool() {
        for closeTop in [265, 279] as [CGFloat] {
            XCTAssertEqual(fit(678, closeTop, cover: true).toolRows, 5)
        }
        XCTAssertEqual(fit(678, 265, cover: true).closeTop, 265)
        // Lower still, the tools that don't fit go in the menu.
        XCTAssertLessThan(fit(678, 300, cover: true).toolRows, 5)
    }
}
