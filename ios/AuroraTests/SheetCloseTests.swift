import SwiftUI
import XCTest
@testable import Aurora

final class SheetCloseTests: XCTestCase {
    /// Settings on the folded Duo: the sheet keeps 76pt of the 84pt status column.
    func testShowsTheColumnButtonInsideADuoSheet() {
        let folded = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 76)
        XCTAssertTrue(SheetCloseLayout.showsColumnButton(insets: folded, idiom: .phone))
        XCTAssertEqual(SheetCloseLayout.bottomPadding(insets: folded), 34)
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

    func testKeepsClearOfTheBottomEdgeWithoutAHomeIndicator() {
        XCTAssertEqual(SheetCloseLayout.bottomPadding(insets: EdgeInsets()), 8)
    }

    /// The capsule is the slim rail's width, not the column's less 6pt a side (72pt on the
    /// unfolded Duo, wider than everything else in the column).
    func testCapsuleIsTheRailsWidth() {
        let unfolded = EdgeInsets(top: 0, leading: 0, bottom: 21, trailing: 84)
        XCTAssertEqual(SheetCloseLayout.capsuleWidth(insets: unfolded, metrics: .standard), 60)
        XCTAssertEqual(SheetCloseLayout.capsuleWidth(insets: unfolded, metrics: .large), 66)
        // A narrow column still gets the most it can hold.
        let narrow = EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 70)
        XCTAssertEqual(SheetCloseLayout.capsuleWidth(insets: narrow, metrics: .large), 58)
    }

    /// On the line the clock and the rail sit on: 6pt left of the window column's middle.
    func testCapsuleCentresOnTheClocksLine() {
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
