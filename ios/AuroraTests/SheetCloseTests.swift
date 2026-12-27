import SwiftUI
import XCTest
@testable import Aurora

final class SheetCloseTests: XCTestCase {
    /// Settings on the folded Duo: the sheet keeps 76pt of the 84pt status column.
    func testFindsTheColumnInsideADuoSheet() {
        let folded = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76)
        XCTAssertTrue(SheetCloseLayout.showsColumnButton(insets: folded, idiom: .phone))
    }

    /// Ordinary iPhones, the Duo unfolded upright or with a sheet that doesn't reach the
    /// column (unfolded sideways, half open), a sideways iPhone's Dynamic Island, and iPad.
    func testNoColumnElsewhere() {
        let upright = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0)
        let island = EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59)
        let duo = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76)
        XCTAssertFalse(SheetCloseLayout.showsColumnButton(insets: upright, idiom: .phone))
        XCTAssertFalse(SheetCloseLayout.showsColumnButton(insets: island, idiom: .phone))
        XCTAssertFalse(SheetCloseLayout.showsColumnButton(insets: duo, idiom: .pad))
    }

    /// Half height on the folded Duo: only the ✕ is in the column, so the rows may use it. All
    /// the way up, or with the phone turned sideways, the clock or the camera is beside them.
    func testRowsUseTheColumnOnlyAtHalfHeight() {
        let duo = EdgeInsets(top: 74, leading: 0, bottom: 34, trailing: 76)
        XCTAssertTrue(SideColumnRoom.isEmpty(insets: duo, sheetHeight: 390, windowHeight: 678, idiom: .phone))
        XCTAssertFalse(SideColumnRoom.isEmpty(insets: duo, sheetHeight: 660, windowHeight: 678, idiom: .phone))
        XCTAssertFalse(SideColumnRoom.isEmpty(insets: duo, sheetHeight: 450, windowHeight: 466, idiom: .phone))
        XCTAssertFalse(SideColumnRoom.isEmpty(insets: duo, sheetHeight: 390, windowHeight: 0, idiom: .phone))
        // Even margins at half height; the column's own width all the way up.
        XCTAssertEqual(SideColumnRoom.trailingRoom(insets: duo, sheetHeight: 390, windowHeight: 678, idiom: .phone), 16)
        XCTAssertEqual(SideColumnRoom.trailingRoom(insets: duo, sheetHeight: 660, windowHeight: 678, idiom: .phone), 76)
    }

    /// An ordinary iPhone's half-height sheet has no column to use.
    func testNoColumnToUseElsewhere() {
        let phone = EdgeInsets(top: 74, leading: 0, bottom: 34, trailing: 0)
        XCTAssertFalse(SideColumnRoom.isEmpty(insets: phone, sheetHeight: 430, windowHeight: 852, idiom: .phone))
        XCTAssertNil(SideColumnRoom.trailingRoom(insets: phone, sheetHeight: 430, windowHeight: 852, idiom: .phone))
    }
}
