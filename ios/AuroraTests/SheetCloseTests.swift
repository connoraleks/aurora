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
}
