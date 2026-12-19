import SwiftUI
import XCTest
@testable import Aurora

final class ColumnToolbarTests: XCTestCase {
    /// The folded Duo: a 678pt window with a 34pt home indicator, so the rail's foot is at 644.
    private let railBottom: CGFloat = 644

    func testSlimWithoutColumnButtons() {
        XCTAssertEqual(DuoTabRailLayout.fit(toolbarBottom: nil, railBottom: railBottom, tabs: 4), .slim)
    }

    /// Bell, gear, options and + end at 378: 258pt of room for a 208pt rail.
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

    /// Options and + on every device; no separate shelf menu.
    func testLibraryHoldsOptionsAndAddOnly() {
        XCTAssertEqual(LibraryToolbarPlan.items(booksMode: true), [.options, .add])
        XCTAssertEqual(LibraryToolbarPlan.items(booksMode: false), [.add])
    }

    /// In a top bar Library's own two stay in the toolbar; in the Duo's side column they move
    /// to the page's count row, so the column holds only the bell and the gear.
    func testLibraryButtonsMoveToThePageInTheColumn() {
        XCTAssertEqual(LibraryToolbarPlan.toolbarItems(booksMode: true, column: false), [.options, .add])
        XCTAssertEqual(LibraryToolbarPlan.pageItems(booksMode: true, column: false), [])
        XCTAssertEqual(LibraryToolbarPlan.toolbarItems(booksMode: true, column: true), [])
        XCTAssertEqual(LibraryToolbarPlan.pageItems(booksMode: true, column: true), [.options, .add])
        XCTAssertEqual(LibraryToolbarPlan.toolbarItems(booksMode: false, column: true), [])
    }

    /// Since Search's round button: the rail's foot sits 68pt higher (60pt button + 8pt gap),
    /// at 576 on the folded Duo.
    private let railBottomWithSearch: CGFloat = 644 - 60 - DuoTabRailLayout.searchButtonGap

    /// Connor's 2026-12-19 screenshot: Library's four column buttons with a Live Activity end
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

    /// The Shelves section: Arrange with more than one shelf, Edit and Delete for the
    /// selected one, nothing for a lone shelf with none selected.
    func testShelvesSection() {
        XCTAssertEqual(LibraryToolbarPlan.shelfActions(shelfSelected: true, shelfCount: 3), [.edit, .arrange, .delete])
        XCTAssertEqual(LibraryToolbarPlan.shelfActions(shelfSelected: true, shelfCount: 1), [.edit, .delete])
        XCTAssertEqual(LibraryToolbarPlan.shelfActions(shelfSelected: false, shelfCount: 3), [.arrange])
        XCTAssertEqual(LibraryToolbarPlan.shelfActions(shelfSelected: false, shelfCount: 1), [])
    }

    func testEmptyShelfActionsShowNoSection() {
        XCTAssertTrue(ShelfMenuActions(edit: nil, arrange: nil, delete: nil).isEmpty)
        XCTAssertFalse(ShelfMenuActions(edit: nil, arrange: {}, delete: nil).isEmpty)
    }
}
