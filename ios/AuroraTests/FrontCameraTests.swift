import UIKit
import XCTest
@testable import Aurora

/// The folded iPhone Duo's camera sits in the top-right corner of a screen with no top safe
/// area; the reader's first line ran under it (Connor, 2026-12-16).
final class FrontCameraTests: XCTestCase {
    private let folded = CGSize(width: 466, height: 678)
    private let foldedSideways = CGSize(width: 678, height: 466)
    private let unfoldedWide = CGSize(width: 951, height: 669)

    /// The reader's margins on the folded Duo before the fix: 44pt above, 48 below, 40 each side.
    private func margins(_ bounds: CGSize, side: CGFloat = 40, camera: CGRect?) -> (top: CGFloat, bottom: CGFloat) {
        DuoFrontCamera.margins(top: 44, bottom: 48, side: side, bounds: bounds, camera: camera)
    }

    func testOnlyAFoldedPhoneHasACornerToKeepClear() {
        XCTAssertNil(DuoFrontCamera.corner(window: unfoldedWide, fold: .unfolded, orientation: .landscapeRight))
        XCTAssertNil(DuoFrontCamera.corner(window: CGSize(width: 440, height: 956), fold: .unknown, orientation: .portrait))
        XCTAssertNotNil(DuoFrontCamera.corner(window: folded, fold: .folded, orientation: .portrait))
    }

    func testTheCornerCoversTheCameraUpright() {
        let corner = DuoFrontCamera.corner(window: folded, fold: .folded, orientation: .portrait)!
        XCTAssertEqual(corner, CGRect(x: 392, y: 0, width: 74, height: 74))
        // The camera itself: about 47pt in from the right edge, 48pt down.
        XCTAssertTrue(corner.contains(CGPoint(x: 466 - 47, y: 48)))
        // The clock under it (about 104pt down) is not part of the corner.
        XCTAssertFalse(corner.contains(CGPoint(x: 466 - 47, y: 104)))
    }

    func testTheCornerFollowsThePhoneTurnedSideways() {
        // Top of the phone to the left: the camera is at the screen's top left.
        XCTAssertEqual(
            DuoFrontCamera.corner(window: foldedSideways, fold: .folded, orientation: .landscapeRight),
            CGRect(x: 0, y: 0, width: 74, height: 74)
        )
        // Top of the phone to the right: bottom right.
        XCTAssertEqual(
            DuoFrontCamera.corner(window: foldedSideways, fold: .folded, orientation: .landscapeLeft),
            CGRect(x: 604, y: 392, width: 74, height: 74)
        )
    }

    func testFoldedTheFirstLineStartsBelowTheCamera() {
        let corner = DuoFrontCamera.corner(window: folded, fold: .folded, orientation: .portrait)
        let result = margins(folded, camera: corner)
        // The text runs to 40pt from the right edge, into the camera's corner (it used to
        // start 44pt down, level with the camera 48pt down).
        XCTAssertEqual(result.top, 80)
        XCTAssertEqual(result.bottom, 48)
        XCTAssertGreaterThan(result.top, 48 + 20)
    }

    func testMarginsWideEnoughToMissTheCameraStayPut() {
        let corner = DuoFrontCamera.corner(window: folded, fold: .folded, orientation: .portrait)
        let result = margins(folded, side: 79, camera: corner)
        XCTAssertEqual(result.top, 44)
        XCTAssertEqual(result.bottom, 48)
    }

    func testSidewaysTheTextClearsWhicheverEndTheCameraIsAt() {
        let topLeft = DuoFrontCamera.corner(window: foldedSideways, fold: .folded, orientation: .landscapeRight)
        var result = margins(foldedSideways, side: 29, camera: topLeft)
        XCTAssertEqual(result.top, 80)
        XCTAssertEqual(result.bottom, 48)

        let bottomRight = DuoFrontCamera.corner(window: foldedSideways, fold: .folded, orientation: .landscapeLeft)
        result = margins(foldedSideways, side: 29, camera: bottomRight)
        XCTAssertEqual(result.top, 44)
        XCTAssertEqual(result.bottom, 80)
    }

    func testOtherDevicesAndTheUnfoldedDuoKeepTheirMargins() {
        let result = margins(unfoldedWide, camera: nil)
        XCTAssertEqual(result.top, 44)
        XCTAssertEqual(result.bottom, 48)
    }

    func testTheBookmarkRibbonSitsBesideTheCamera() {
        let corner = DuoFrontCamera.corner(window: folded, fold: .folded, orientation: .portrait)
        // Left of the corner (which starts 74pt in), not 28pt in, under the camera.
        XCTAssertEqual(DuoFrontCamera.topTrailingInset(28, bounds: folded, camera: corner), 80)
        // No camera in that corner: where it always was.
        XCTAssertEqual(DuoFrontCamera.topTrailingInset(28, bounds: folded, camera: nil), 28)
        let topLeft = DuoFrontCamera.corner(window: foldedSideways, fold: .folded, orientation: .landscapeRight)
        XCTAssertEqual(DuoFrontCamera.topTrailingInset(28, bounds: foldedSideways, camera: topLeft), 28)
        let bottomRight = DuoFrontCamera.corner(window: foldedSideways, fold: .folded, orientation: .landscapeLeft)
        XCTAssertEqual(DuoFrontCamera.topTrailingInset(28, bounds: foldedSideways, camera: bottomRight), 28)
    }
}
