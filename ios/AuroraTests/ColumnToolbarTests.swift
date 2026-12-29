import SwiftUI
import XCTest
@testable import Aurora

final class ColumnToolbarTests: XCTestCase {
    /// The folded Duo: a 678pt window with a 34pt home indicator, so the rail's foot is at 644.
    private let railBottom: CGFloat = 644

    func testSlimWithoutColumnButtons() {
        XCTAssertEqual(DuoTabRailLayout.fit(toolbarBottom: nil, railBottom: railBottom, tabs: 4), .slim)
    }

    /// Four buttons (Library's old options and + under bell and gear) end at 378: 258pt of room for a 208pt rail.
    func testFourButtonsLeaveTheRailSlim() {
        XCTAssertEqual(DuoTabRailLayout.fit(toolbarBottom: 378, railBottom: railBottom, tabs: 4), .slim)
    }

    /// The same four with a Live Activity pushing them 60pt down: shorter tabs, labels kept.
    func testLiveActivityShortensTheTabs() {
        let fit = DuoTabRailLayout.fit(toolbarBottom: 438, railBottom: railBottom, tabs: 4)
        XCTAssertEqual(fit, DuoTabRailLayout.Fit(tabHeight: 47, padding: 4, showsLabels: true))
        XCTAssertLessThanOrEqual(fit.height(tabs: 4), railBottom - 438 - DuoTabRailLayout.toolbarGap)
    }

    /// The labels go only when a labelled tab would drop under 44pt.
    func testIconsOnlyWhenLabelsNoLongerFit() {
        let lastLabelled = DuoTabRailLayout.fit(toolbarBottom: 452, railBottom: railBottom, tabs: 4)
        XCTAssertEqual(lastLabelled, DuoTabRailLayout.Fit(tabHeight: 44, padding: 4, showsLabels: true))
        let iconsOnly = DuoTabRailLayout.fit(toolbarBottom: 460, railBottom: railBottom, tabs: 4)
        XCTAssertEqual(iconsOnly, DuoTabRailLayout.Fit(tabHeight: 44, padding: 0, showsLabels: false))
        XCTAssertEqual(iconsOnly.height(tabs: 4), 176)
    }

    /// Since Search's round button: the rail's foot sits 68pt higher (60pt button + 8pt gap),
    /// at 576 on the folded Duo.
    private let railBottomWithSearch: CGFloat = 644 - 60 - DuoTabRailLayout.searchButtonGap

    /// Connor's 2026-12-19 screenshot: Library's four column buttons of then with a Live Activity end
    /// about 438pt down, and not even the icon-only rail (176pt) fits above Search any more.
    func testFourColumnButtonsWithALiveActivityNoLongerFitAboveSearch() {
        let room = railBottomWithSearch - 438 - DuoTabRailLayout.toolbarGap
        XCTAssertLessThan(room, DuoTabRailLayout.fit(toolbarBottom: 438, railBottom: railBottomWithSearch, tabs: 4).height(tabs: 4))
    }

    /// Bell and gear alone end at 274pt, 334 with a Live Activity: the slim rail fits above
    /// Search either way, at both icon sizes (Large keeps its labels).
    func testBellAndGearLeaveRoomAboveSearch() {
        for bottom: CGFloat in [274, 334] {
            let fit = DuoTabRailLayout.fit(toolbarBottom: bottom, railBottom: railBottomWithSearch, tabs: 4)
            XCTAssertEqual(fit, .slim)
            let large = IconMetrics(.large)
            let largeBottom = 644 - DuoTabRailLayout.searchButtonSide(metrics: large) - DuoTabRailLayout.searchButtonGap
            let largeFit = DuoTabRailLayout.fit(toolbarBottom: bottom, railBottom: largeBottom, tabs: 4, metrics: large)
            XCTAssertTrue(largeFit.showsLabels)
            XCTAssertLessThanOrEqual(largeFit.height(tabs: 4), largeBottom - bottom - DuoTabRailLayout.toolbarGap)
        }
    }

    /// The most the rule allows, one button of a tab's own under bell and gear (ending at 386pt
    /// with a Live Activity): the rail still fits above Search, icons only at worst. No tab uses
    /// it today (Friends' Add a friend went 2026-12-19), so every tab root reads bell, gear.
    func testThreeColumnButtonsStillFitAboveSearch() {
        let fit = DuoTabRailLayout.fit(toolbarBottom: 386, railBottom: railBottomWithSearch, tabs: 4)
        XCTAssertLessThanOrEqual(fit.height(tabs: 4), railBottomWithSearch - 386 - DuoTabRailLayout.toolbarGap)
    }

    /// The folded Duo with the keyboard up in a chat (Connor's 2026-12-29 screenshot): the rail starts
    /// 368pt down and the keyboard 374pt, so it hides everything but an edge. The tabs make way.
    func testTheKeyboardTakesTheRailsPlace() {
        let top = railBottomWithSearch - DuoTabRailLayout.Fit.slim.height(tabs: 4)
        XCTAssertEqual(top, 368)
        XCTAssertTrue(DuoTabRailLayout.isCovered(top: top, foot: railBottom, keyboardTop: 374))
        XCTAssertFalse(DuoTabRailLayout.isCovered(top: top, foot: railBottom, keyboardTop: nil))
        // The slim bar that comes with a keyboard of your own reaches only Search.
        XCTAssertFalse(DuoTabRailLayout.isCovered(top: top, foot: railBottom, keyboardTop: 678 - 69))
    }

    /// A keyboard on its way out is below the window, or has no frame when iOS fades it.
    func testAKeyboardOnItsWayOutIsNone() {
        XCTAssertEqual(KeyboardTop.find(CGRect(x: 0, y: 374, width: 466, height: 304), windowHeight: 678), 374)
        XCTAssertNil(KeyboardTop.find(CGRect(x: 0, y: 678, width: 466, height: 304), windowHeight: 678))
        XCTAssertNil(KeyboardTop.find(.zero, windowHeight: 678))
    }
}
