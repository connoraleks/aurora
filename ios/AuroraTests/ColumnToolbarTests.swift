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
