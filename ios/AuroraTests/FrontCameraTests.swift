import ReaderKit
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

    // MARK: - The running title in the band beside the camera

    func testFoldedATitleFitsBesideTheCameraCentredOnTheText() {
        let corner = DuoFrontCamera.corner(window: folded, fold: .folded, orientation: .portrait)
        // Text 40pt from each edge, starting 80pt down.
        let inset = DuoFrontCamera.titleInset(top: 80, margin: 40, bounds: folded, camera: corner)
        XCTAssertEqual(inset, 46)
        let frame = RunningTitle.frame(text: CGRect(x: 40, y: 80, width: 386, height: 550), inset: 46)
        XCTAssertEqual(frame, CGRect(x: 86, y: 40, width: 294, height: 16))
        // Centred on the text, short of the camera's corner, above the first line.
        XCTAssertEqual(frame.midX, 233)
        XCTAssertLessThan(frame.maxX, corner!.minX)
        XCTAssertLessThan(frame.maxY, 80)
    }

    /// At the largest text size the page number and the title were cut off top and bottom.
    func testMarginTextIsWholeAtTheLargestTextSize() {
        let largest = UIFont.systemFont(ofSize: MarginText.largest)
        let height = MarginText.height(of: largest)
        XCTAssertGreaterThanOrEqual(height, largest.lineHeight)
        let text = CGRect(x: 40, y: 80, width: 386, height: 550)
        // Under the text and on the page, in the narrowest margin a page has.
        let number = MarginText.pageNumber(text: text, margin: 36, height: height)
        XCTAssertGreaterThanOrEqual(number.minY, text.maxY + 4)
        XCTAssertLessThanOrEqual(number.maxY, text.maxY + 36)
        // The title grows upward, away from the first line.
        let title = RunningTitle.frame(text: text, inset: 46, height: height)
        XCTAssertEqual(title.maxY, text.minY - RunningTitle.gapToText)
        XCTAssertGreaterThanOrEqual(title.minY, 0)
        // At the usual size nothing moves.
        let usual = MarginText.height(of: .systemFont(ofSize: 11))
        XCTAssertEqual(usual, RunningTitle.height)
        XCTAssertEqual(MarginText.pageNumber(text: text, margin: 48, height: usual), CGRect(x: 40, y: 640, width: 386, height: 16))
    }

    func testNoTitleWhereThereIsNoBandBesideTheCamera() {
        let corner = DuoFrontCamera.corner(window: folded, fold: .folded, orientation: .portrait)
        // Text level with the camera (margins wide enough to miss it): no band above it.
        XCTAssertNil(DuoFrontCamera.titleInset(top: 44, margin: 79, bounds: folded, camera: corner))
        // Other devices and the unfolded Duo.
        XCTAssertNil(DuoFrontCamera.titleInset(top: 44, margin: 40, bounds: unfoldedWide, camera: nil))
        XCTAssertNil(DuoFrontCamera.titleInset(top: 68, margin: 34, bounds: CGSize(width: 402, height: 874), camera: nil))
        // The camera at the foot of a sideways screen.
        let bottomRight = DuoFrontCamera.corner(window: foldedSideways, fold: .folded, orientation: .landscapeLeft)
        XCTAssertNil(DuoFrontCamera.titleInset(top: 44, margin: 29, bounds: foldedSideways, camera: bottomRight))
    }

    func testATitleStaysClearOfACameraAtTheTopLeft() {
        let topLeft = DuoFrontCamera.corner(window: foldedSideways, fold: .folded, orientation: .landscapeRight)
        XCTAssertEqual(DuoFrontCamera.titleInset(top: 80, margin: 29, bounds: foldedSideways, camera: topLeft), 57)
    }

    func testNoTitleWithoutRoomForOne() {
        let corner = DuoFrontCamera.corner(window: folded, fold: .folded, orientation: .portrait)
        // Very wide margins leave under 120pt of text to centre a title on.
        XCTAssertNil(DuoFrontCamera.titleInset(top: 80, margin: 180, bounds: folded, camera: corner))
    }

    func testTheTitleIsTheChapterExceptWhereAChapterOpens() {
        XCTAssertEqual(RunningTitle.text(book: "The Lamp", chapter: "Chapter 3", opensChapter: false), "Chapter 3")
        // The chapter's own heading is right below on the page it opens on.
        XCTAssertEqual(RunningTitle.text(book: "The Lamp", chapter: "Chapter 3", opensChapter: true), "The Lamp")
        // A book that doesn't name its chapters.
        XCTAssertEqual(RunningTitle.text(book: "The Lamp", chapter: nil, opensChapter: false), "The Lamp")
        XCTAssertEqual(RunningTitle.text(book: " The Lamp ", chapter: "  ", opensChapter: false), "The Lamp")
    }

    /// The page number and the running title are small text, so their faded ink still has to
    /// read at 4.5:1 on every page colour, and stays quieter than the text itself.
    func testMarginInkIsReadableOnEveryTheme() {
        for theme in [ReaderTheme.paper, .sepia, .night] {
            let ink = theme.marginInk
            XCTAssertGreaterThanOrEqual(ReaderTheme.contrast(ink, theme.background), 4.5)
            XCTAssertLessThan(
                ReaderTheme.contrast(ink, theme.background),
                ReaderTheme.contrast(theme.text, theme.background)
            )
        }
        XCTAssertEqual(ReaderTheme.contrast(RGBA(hex: 0x000000), RGBA(hex: 0xFFFFFF)), 21, accuracy: 0.01)
        // Text that is itself too faint to fade is left alone.
        let faint = ReaderTheme(text: RGBA(hex: 0x888888), background: RGBA(hex: 0xFFFFFF), link: RGBA(hex: 0x1F5FBF), isDark: false)
        XCTAssertEqual(faint.marginInk, faint.text)
    }
}
