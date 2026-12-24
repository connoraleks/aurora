import SwiftUI
import XCTest
@testable import Aurora

final class SheetCloseTests: XCTestCase {
    /// Settings on the folded Duo: the sheet keeps 76pt of the 84pt status column.
    func testShowsTheColumnButtonInsideADuoSheet() {
        let folded = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76)
        XCTAssertTrue(SheetCloseLayout.showsColumnButton(insets: folded, idiom: .phone))
    }

    /// Ordinary iPhones, the Duo unfolded upright or with a sheet that doesn't reach the
    /// column (unfolded sideways, half open), a sideways iPhone's Dynamic Island, and iPad.
    func testNoColumnButtonElsewhere() {
        let upright = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0)
        let island = EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59)
        let duo = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76)
        XCTAssertFalse(SheetCloseLayout.showsColumnButton(insets: upright, idiom: .phone))
        XCTAssertFalse(SheetCloseLayout.showsColumnButton(insets: island, idiom: .phone))
        XCTAssertFalse(SheetCloseLayout.showsColumnButton(insets: duo, idiom: .pad))
    }

    /// Under the clock and battery, where iOS's own column buttons and the reader's close are.
    func testTheCloseSitsJustUnderTheStatusItems() {
        // A full-height sheet starts 8pt down; iOS says the status items end 166pt into it.
        XCTAssertEqual(SheetCloseLayout.closeTop(statusItemsEnd: 166, sheetMinY: 8), 166)
        // A Live Activity pushes them 90pt down, and the close with them.
        XCTAssertEqual(SheetCloseLayout.closeTop(statusItemsEnd: 256, sheetMinY: 8), 256)
        // Nothing read yet (or before iOS 27.1): where they usually end, from the window's top.
        XCTAssertEqual(SheetCloseLayout.closeTop(statusItemsEnd: nil, sheetMinY: 8), 166)
        // A sheet over a sheet starts a little lower and still covers them.
        XCTAssertEqual(SheetCloseLayout.closeTop(statusItemsEnd: nil, sheetMinY: 20), 154)
    }

    /// A half-height sheet starts below the clock and battery: the top of its own column.
    func testAShortSheetHasItAtTheTopOfItsColumn() {
        XCTAssertEqual(SheetCloseLayout.closeTop(statusItemsEnd: nil, sheetMinY: 340), 12)
        // Whatever was read while it was taller.
        XCTAssertEqual(SheetCloseLayout.closeTop(statusItemsEnd: 166, sheetMinY: 340), 12)
    }

    /// Turned so the camera is at the foot of the column, iOS hides the clock and battery:
    /// the close goes to the top, level with the reader's.
    func testWithTheCameraAtTheFootItGoesToTheTop() {
        XCTAssertEqual(SheetCloseLayout.closeTop(statusItemsEnd: nil, sheetMinY: 8, cameraFoot: 82), 16)
        XCTAssertEqual(SheetCloseLayout.closeTop(statusItemsEnd: 166, sheetMinY: 8, cameraFoot: 82), 16)
        XCTAssertEqual(SheetCloseLayout.closeTop(statusItemsEnd: nil, sheetMinY: 340, cameraFoot: 82), 12)
    }

    /// A sheet too short to hold it in the column keeps it in its bar.
    func testOnlyWhereTheColumnHasRoom() {
        let folded = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76)
        XCTAssertTrue(SheetCloseLayout.fits(closeTop: 166, side: 48, sheetHeight: 670, insets: folded))
        XCTAssertTrue(SheetCloseLayout.fits(closeTop: 12, side: 48, sheetHeight: 260, insets: folded))
        XCTAssertFalse(SheetCloseLayout.fits(closeTop: 12, side: 48, sheetHeight: 90, insets: folded))
        // Clear of the camera too.
        XCTAssertFalse(SheetCloseLayout.fits(closeTop: 12, side: 56, sheetHeight: 140, insets: folded, cameraFoot: 82))
        XCTAssertTrue(SheetCloseLayout.fits(closeTop: 12, side: 56, sheetHeight: 150, insets: folded, cameraFoot: 82))
    }

    /// Still a full touch target at either icon size.
    func testTheCloseIsAFullTouchTarget() {
        XCTAssertGreaterThanOrEqual(IconMetrics.standard.closeHeight, 44)
        XCTAssertGreaterThanOrEqual(IconMetrics.large.closeHeight, 44)
    }

    /// On the line the clock and the rail sit on: 6pt left of the window column's middle.
    func testTheCloseCentresOnTheClocksLine() {
        // Unfolded sideways, the sheet fills the 951pt window: 42 + 6 from its edge.
        let unfolded = EdgeInsets(top: 0, leading: 0, bottom: 21, trailing: 84)
        XCTAssertEqual(SheetCloseLayout.centerFromTrailing(insets: unfolded, sheetMaxX: 951, window: (951, 84)), 48)
        // Folded, a sheet that stops 8pt short of the screen edge keeps a 76pt column.
        let folded = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76)
        XCTAssertEqual(SheetCloseLayout.centerFromTrailing(insets: folded, sheetMaxX: 458, window: (466, 84)), 40)
        // Nothing measured: the sheet's own column, moved onto the same line.
        XCTAssertEqual(SheetCloseLayout.centerFromTrailing(insets: folded, sheetMaxX: nil, window: nil), 44)
        // A measure that puts the line outside the sheet's column isn't trusted.
        XCTAssertEqual(SheetCloseLayout.centerFromTrailing(insets: folded, sheetMaxX: 300, window: (466, 84)), 44)
    }
}
