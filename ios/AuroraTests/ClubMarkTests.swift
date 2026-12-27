@testable import Aurora
import UIKit
import XCTest

/// Where club marks go: the chips and the panel on a page, and the spots of an audiobook.
final class ClubMarkTests: XCTestCase {
    private func passage(_ anchor: Double, comments: Int, reactions: [Passage.Tally] = [.init(kind: "wow", count: 1, mine: false)]) -> Passage {
        Passage(id: UUID(), kind: "audio", quote: nil, label: "3. Weather", fromPercent: anchor, anchorPercent: anchor,
                createdAt: "2026-12-25T00:00:00Z", commentCount: comments, reactions: reactions)
    }

    // MARK: In the reader

    func testChipsKeepApartAndOnThePage() {
        XCTAssertEqual(ClubMarkLayout.spread([], height: 30, within: 0 ... 500), [])
        XCTAssertEqual(ClubMarkLayout.spread([200], height: 30, within: 0 ... 500), [200])
        // The answer is in the order asked, whichever is higher on the page.
        XCTAssertEqual(ClubMarkLayout.spread([210, 200], height: 30, within: 0 ... 500), [234, 200])
        XCTAssertEqual(ClubMarkLayout.spread([2], height: 30, within: 0 ... 500), [15])
        // At the foot they stack upward.
        XCTAssertEqual(ClubMarkLayout.spread([490, 495, 499], height: 30, within: 0 ... 500), [417, 451, 485])
    }

    /// Folded with the widest margins, the text starts beside the camera and the chip of a
    /// comment on the first lines went under it.
    func testChipsStayClearOfTheCamera() {
        let text = CGRect(x: 79, y: 44, width: 308, height: 586)
        let camera = CGRect(x: 392, y: 0, width: 74, height: 74)
        let room = ClubMarkLayout.room(text: text, width: 466, chip: 40, camera: camera)
        XCTAssertEqual(room, 78 ... 630)
        XCTAssertEqual(ClubMarkLayout.spread([60, 300], height: 30, within: room), [93, 300])
        // Text that already starts below it, and every other phone: as far as the text.
        XCTAssertEqual(ClubMarkLayout.room(text: CGRect(x: 40, y: 80, width: 386, height: 550), width: 466, chip: 40, camera: camera), 80 ... 630)
        XCTAssertEqual(ClubMarkLayout.room(text: text, width: 466, chip: 40, camera: nil), 44 ... 630)
        // On its side the camera is by the foot of the right-hand page, or on the left where no chip is.
        let side = CGRect(x: 30, y: 44, width: 220, height: 374)
        XCTAssertEqual(ClubMarkLayout.room(text: side, width: 339, chip: 40, camera: CGRect(x: 265, y: 392, width: 74, height: 74)), 44 ... 388)
        XCTAssertEqual(ClubMarkLayout.room(text: side, width: 339, chip: 40, camera: CGRect(x: 604, y: 392, width: 74, height: 74)), 44 ... 418)
        XCTAssertEqual(ClubMarkLayout.room(text: side, width: 339, chip: 40, camera: CGRect(x: 0, y: 0, width: 74, height: 74)), 44 ... 418)
    }

    func testThePanelFloatsUnderTheWordsThenOverThemThenAtTheFoot() {
        let page = CGRect(x: 0, y: 0, width: 466, height: 700), size = CGSize(width: 376, height: 110)
        let insets = UIEdgeInsets(top: 40, left: 0, bottom: 20, right: 0)
        func frame(_ selection: CGRect, isWord: Bool = false) -> CGRect { SelectionPanelPlace.frame(size: size, selection: selection, isWord: isWord, in: page, insets: insets) }
        XCTAssertEqual(frame(CGRect(x: 100, y: 200, width: 200, height: 40)), CGRect(x: 12, y: 264, width: 376, height: 110))
        XCTAssertEqual(frame(CGRect(x: 300, y: 560, width: 150, height: 40)), CGRect(x: 80, y: 426, width: 376, height: 110))
        XCTAssertEqual(frame(CGRect(x: 20, y: 60, width: 420, height: 600)), CGRect(x: 42, y: 570, width: 376, height: 110))
        // One word: over it, so the lines after it are free to drag on to. Under it by the top.
        XCTAssertEqual(frame(CGRect(x: 100, y: 200, width: 60, height: 20), isWord: true).minY, 66)
        XCTAssertEqual(frame(CGRect(x: 100, y: 80, width: 60, height: 20), isWord: true).minY, 124)
        // Wider than what's left at the side: it stays on the page.
        XCTAssertEqual(frame(CGRect(x: 0, y: 200, width: 20, height: 20)).minX, 10)
    }

    /// The folded Duo, a word near the right edge high on the page: the panel's corner went
    /// under the camera.
    func testThePanelStaysClearOfTheCamera() {
        let folded = CGRect(x: 0, y: 0, width: 466, height: 678), size = CGSize(width: 376, height: 170)
        func frame(_ selection: CGRect, in page: CGRect, camera: CGRect?) -> CGRect {
            SelectionPanelPlace.frame(size: size, selection: selection, isWord: true, in: page, insets: .zero, camera: camera)
        }
        let corner = CGRect(x: 392, y: 0, width: 74, height: 74)
        let high = CGRect(x: 380, y: 240, width: 40, height: 20)
        XCTAssertEqual(frame(high, in: folded, camera: nil), CGRect(x: 80, y: 46, width: 376, height: 170))
        XCTAssertEqual(frame(high, in: folded, camera: corner), CGRect(x: 10, y: 46, width: 376, height: 170))
        // Below the camera it stays by the word.
        XCTAssertEqual(frame(CGRect(x: 380, y: 400, width: 40, height: 20), in: folded, camera: corner).minX, 80)
        // Turned sideways the camera is at the top left, or at the bottom right.
        let sideways = CGRect(x: 0, y: 0, width: 678, height: 466)
        XCTAssertEqual(
            frame(CGRect(x: 40, y: 240, width: 40, height: 20), in: sideways, camera: CGRect(x: 0, y: 0, width: 74, height: 74)),
            CGRect(x: 80, y: 46, width: 376, height: 170)
        )
        let low = SelectionPanelPlace.frame(
            size: size, selection: CGRect(x: 600, y: 240, width: 40, height: 20), in: sideways, insets: .zero,
            camera: CGRect(x: 604, y: 392, width: 74, height: 74)
        )
        XCTAssertEqual(low, CGRect(x: 222, y: 284, width: 376, height: 170))
    }

    /// Unfolded, two facing pages of the sample book run from 26% to 58%: comments on the
    /// right-hand page weren't looked up.
    @MainActor
    func testCommentsAreLookedUpFromBothEndsOfWhatIsShowing() {
        let showing = (from: 26.2, to: 58.5)
        for percent in [18.3, 26.2, 39.2, 46.04, 49.9, 66.4] { XCTAssertTrue(ClubMarks.isNear(percent, showing: showing), "\(percent)") }
        for percent in [18.1, 66.6] { XCTAssertFalse(ClubMarks.isNear(percent, showing: showing), "\(percent)") }
    }

    // MARK: In the player

    /// A ten-hour book: a percent is six minutes.
    private func percent(_ seconds: Double) -> Double { seconds / 360 }

    func testHeardSpotsEndWhereTheAudioIs() {
        let scopes = HeardSpots.scopes(at: 14_760, chapter: ("3. Weather", 14_400 ... 18_000), percent: percent)
        XCTAssertEqual(scopes.map(\.label), ["Last 30 sec", "Last 2 min", "This chapter"])
        XCTAssertEqual(scopes[0].spot, PassageSpot(kind: .audio, from: 40.92, to: 41, label: "3. Weather"))
        XCTAssertEqual(scopes[1].spot, PassageSpot(kind: .audio, from: 40.67, to: 41, label: "3. Weather"))
        // A chapter opens once it's over, however far in the writer is.
        XCTAssertEqual(scopes[2].spot, PassageSpot(kind: .chapter, from: 40, to: 50, label: "3. Weather"))
        XCTAssertEqual(Passages.opensText(scopes[0].spot), "Opens for each person at 41%, in their book or their audio.")
        // At the very start there is less than that to look back on, and no chapters to offer.
        let start = HeardSpots.scopes(at: 10, chapter: nil, percent: percent)
        XCTAssertEqual(start.map(\.spot.from), [0, 0])
        XCTAssertEqual(start.count, 2)
    }

    func testAMarkShowsWhileItGoesBy() {
        let one = passage(41, comments: 1), later = passage(41.2, comments: 2), quiet = passage(41.1, comments: 0, reactions: [])
        let ends: [Double] = [41.5, 100]
        func by(_ at: Double, _ prefs: ClubMarkPrefs = ClubMarkPrefs()) -> UUID? {
            HeardSpots.goingBy([later, one, quiet], from: at - 0.33, to: at, chapterEnds: ends, prefs: prefs)?.id
        }
        XCTAssertNil(by(40.9))
        XCTAssertEqual(by(41), one.id)
        XCTAssertEqual(by(41.15), one.id)
        XCTAssertEqual(by(41.25), later.id)
        XCTAssertNil(by(41.6))
        XCTAssertNil(by(41.25, ClubMarkPrefs(show: false)))
        // Waiting for the chapter's end, they come once it's over.
        XCTAssertNil(by(41.25, ClubMarkPrefs(waitForChapter: true)))
        XCTAssertNotNil(by(41.55, ClubMarkPrefs(waitForChapter: true)))
    }
}
