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

    // MARK: The tools across the bottom (every other iPhone)

    /// Six tools have a button each beside the light/dark switch on the narrowest iPhone;
    /// zoomed to 320 the last ones share a menu.
    func testBottomToolsFitTheNarrowestIPhone() {
        func across(_ width: CGFloat) -> CGFloat { width - 28 - 10 - 44 }
        XCTAssertEqual(ReaderToolCapsule.rows(tools: 6, across: across(375)), 6)
        XCTAssertEqual(ReaderToolCapsule.rows(tools: 5, across: across(375)), 5)
        let zoomed = ReaderToolCapsule.rows(tools: 6, across: across(320))
        XCTAssertLessThan(zoomed, 6)
        XCTAssertLessThanOrEqual(CGFloat(zoomed) * 44 + CGFloat(zoomed - 1) * 2 + 12, across(320))
    }

    // MARK: The front camera at the column's foot (folded, turned right)

    private let turnedRight = CGSize(width: 678, height: 466)

    func testFindsTheCameraAtTheFoot() {
        // As iOS 27.2 reports them turned right: the camera, and the area it's kept clear in.
        let regions = [CGRect(x: 611, y: 399, width: 37, height: 37), CGRect(x: 594, y: 384, width: 84, height: 82)]
        XCTAssertEqual(CameraFoot.find(in: regions, size: turnedRight), 82)
        // In a full-height sheet, 8pt in from the window's edges.
        let sheet = [CGRect(x: 603, y: 391, width: 37, height: 37), CGRect(x: 586, y: 376, width: 84, height: 82)]
        XCTAssertEqual(CameraFoot.find(in: sheet, size: CGSize(width: 662, height: 458)), 82)
    }

    func testNoFootWhereTheCameraIsElsewhere() {
        let camera = CGRect(x: 399, y: 29, width: 37, height: 37)
        XCTAssertEqual(CameraFoot.find(in: [], size: turnedRight), 0)
        // Folded upright: camera, clock and battery at the top.
        XCTAssertEqual(CameraFoot.find(in: [camera, region(folded, to: 174)], size: folded), 0)
        // Turned left: the top leading corner.
        XCTAssertEqual(CameraFoot.find(in: [CGRect(x: 29, y: 29, width: 37, height: 37), CGRect(x: 0, y: 0, width: 84, height: 82)],
                                       size: turnedRight), 0)
        // Unfolded, both ways up.
        XCTAssertEqual(CameraFoot.find(in: [region(sideways, to: 124)], size: sideways), 0)
        XCTAssertEqual(CameraFoot.find(in: [CGRect(x: 525, y: 0, width: 144, height: 82)], size: CGSize(width: 669, height: 951)), 0)
    }

    /// Turned right the clock is gone from the top, so close goes there and the tools end
    /// above the camera, all of them on the screen.
    func testReaderColumnKeepsOffTheCamera() {
        let rail = ReaderRailMetrics(insets: column, size: turnedRight, cameraFoot: 82)
        XCTAssertEqual(rail.closeTop, 24)
        for cover in [false, true] {
            let found = ReaderRailFit.fit(height: 466, closeTop: rail.closeTop, cameraFoot: 82,
                                          coverButton: cover, switchButton: true, tools: 5)
            XCTAssertGreaterThanOrEqual(found.foot, 82)
            XCTAssertEqual(found.closeTop, 24)
            // Book mode adds a button: the last tools share a menu.
            XCTAssertEqual(found.toolRows, cover ? 4 : 5)
            XCTAssertLessThanOrEqual(found.height(button: 48, coverButton: cover, switchButton: true), 466)
        }
    }

    func testSheetCloseKeepsOffTheCamera() {
        XCTAssertEqual(SheetCloseLayout.bottomPadding(insets: column, cameraFoot: 82), 82)
        XCTAssertEqual(SheetCloseLayout.bottomPadding(insets: column, cameraFoot: 0), 34)
    }

    /// The rail raised above the camera (its foot at 316 of 466, over Search): labels on a
    /// tab's first screen, icons only under a page's Back and one button.
    func testTabRailRaisedAboveTheCamera() {
        let railBottom = 466 - 82 - DuoTabRailLayout.searchButtonSide(metrics: .standard) - DuoTabRailLayout.searchButtonGap
        let root = DuoTabRailLayout.fit(toolbarBottom: 124, railBottom: railBottom, tabs: 4)
        XCTAssertTrue(root.showsLabels)
        let page = DuoTabRailLayout.fit(toolbarBottom: 132, railBottom: railBottom, tabs: 4)
        XCTAssertFalse(page.showsLabels)
        XCTAssertGreaterThanOrEqual(railBottom - page.height(tabs: 4), 132)
    }
}
