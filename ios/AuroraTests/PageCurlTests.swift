import CoreGraphics
import XCTest
@testable import Aurora

final class PageCurlTests: XCTestCase {
    private let size = CGSize(width: 466, height: 600)

    func testPageAtRestIsFlat() {
        let state = CurlGeometry.state(finger: CGPoint(x: 466, y: 480), grabY: 480, size: size)
        for x in stride(from: 0.0, through: 460.0, by: 20.0) {
            for y in [0.0, 300.0, 600.0] {
                XCTAssertEqual(state.deform(CGPoint(x: x, y: y)).z, 0, "(\(x), \(y)) should lie flat")
            }
        }
    }

    func testGrabbedPointFollowsTheFinger() {
        // Fingers the page can reach without the fold leaning so far it would pull at the spine.
        for finger in [CGPoint(x: 200, y: 450), CGPoint(x: 0, y: 450), CGPoint(x: -150, y: 450), CGPoint(x: 120, y: 430)] {
            let state = CurlGeometry.state(finger: finger, grabY: 450, size: size)
            let landed = state.deform(CGPoint(x: 466, y: 450))
            XCTAssertEqual(landed.x, finger.x, accuracy: 1, "x for \(finger)")
            XCTAssertEqual(landed.y, finger.y, accuracy: 1, "y for \(finger)")
        }
    }

    func testFullyTurnedPageLiesMirroredAcrossTheSpine() {
        let state = CurlGeometry.state(finger: CGPoint(x: -466, y: 300), grabY: 300, size: size)
        XCTAssertLessThan(state.radius, 1)
        for x in [50.0, 200.0, 466.0] {
            let point = state.deform(CGPoint(x: x, y: 120))
            XCTAssertEqual(point.x, -x, accuracy: 2)
            XCTAssertEqual(point.y, 120, accuracy: 0.01)
        }
    }

    func testSpineStaysAttached() {
        for fx in stride(from: -466.0, through: 466.0, by: 37) {
            for fy in stride(from: -100.0, through: 700.0, by: 50) {
                for grab in [20.0, 300.0, 580.0] {
                    let state = CurlGeometry.state(finger: CGPoint(x: fx, y: fy), grabY: grab, size: size)
                    XCTAssertLessThanOrEqual(state.distancePastAxis(CGPoint(x: 0, y: 0)), 0.01)
                    XCTAssertLessThanOrEqual(state.distancePastAxis(CGPoint(x: 0, y: 600)), 0.01)
                }
            }
        }
    }

    func testFoldNeverLeansPastTheLimit() {
        let state = CurlGeometry.state(finger: CGPoint(x: 460, y: -100), grabY: 590, size: size)
        let lean = abs(atan2(state.normal.dy, state.normal.dx))
        XCTAssertLessThanOrEqual(lean, CurlGeometry.maxTilt + 0.0001)
        XCTAssertGreaterThan(state.normal.dx, 0)
    }

    func testBendIsFullestMidTurn() {
        let start = CurlGeometry.state(finger: CGPoint(x: 460, y: 400), grabY: 400, size: size)
        let middle = CurlGeometry.state(finger: CGPoint(x: 0, y: 400), grabY: 400, size: size)
        let end = CurlGeometry.state(finger: CGPoint(x: -460, y: 400), grabY: 400, size: size)
        XCTAssertGreaterThan(middle.radius, start.radius)
        XCTAssertGreaterThan(middle.radius, end.radius)
        XCTAssertEqual(middle.radius, CurlGeometry.baseRadius(width: 466), accuracy: 0.01)
    }

    // MARK: Smooth motion

    /// The corners of the page and the middle of its free edge, where they are on screen.
    private func corners(_ state: CurlState) -> [CGPoint] {
        [CGPoint(x: 466, y: 0), CGPoint(x: 466, y: 300), CGPoint(x: 466, y: 600), CGPoint(x: 233, y: 600)].map {
            let point = state.deform($0)
            return CGPoint(x: point.x, y: point.y)
        }
    }

    func testAPageOnlyJustLiftedHasHardlyMoved() {
        // A few points of finger movement right at the edge, in any direction, move the page
        // by about as much: no corner swings over (the fold used to lean at once, and a
        // corner far from the finger would jump a couple of hundred points).
        let rest = CGPoint(x: 466, y: 480)
        let flat = corners(CurlGeometry.state(finger: rest, grabY: 480, size: size))
        for finger in [CGPoint(x: 465, y: 480), CGPoint(x: 464, y: 470), CGPoint(x: 462, y: 492), CGPoint(x: 466, y: 474), CGPoint(x: 460, y: 481)] {
            let lifted = corners(CurlGeometry.state(finger: finger, grabY: 480, size: size))
            let moved = hypot(finger.x - rest.x, finger.y - rest.y)
            for (a, b) in zip(flat, lifted) {
                XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 3 * moved + 4, "finger at \(finger)")
            }
        }
    }

    func testATapsTurnMovesEvenly() {
        // Frame by frame at 120 a second, both ways: nothing on the page jumps, and nothing
        // changes speed sharply (a corner in the motion reads as a stutter).
        let frames = 41
        for forward in [true, false] {
            var last: [CGPoint]?
            var lastStep: [CGFloat]?
            for frame in 0 ... frames {
                let e = CurlGeometry.tapProgress(CGFloat(frame) / CGFloat(frames))
                let from: CGFloat = forward ? 466 : -466
                let finger = CGPoint(x: from + (-from - from) * e, y: 492 - 30 * sin(.pi * e))
                let now = corners(CurlGeometry.state(finger: finger, grabY: 492, size: size))
                if let last {
                    let step = zip(now, last).map { $0.x - $1.x }
                    for moved in step { XCTAssertLessThan(abs(moved), 48, "frame \(frame)") }
                    if let lastStep {
                        for (a, b) in zip(step, lastStep) { XCTAssertLessThan(abs(a - b), 13, "frame \(frame)") }
                    }
                    lastStep = step
                }
                last = now
            }
        }
    }

    func testATapIsAnsweredAtOnceAndEndsAtRest() {
        XCTAssertEqual(CurlGeometry.tapProgress(0), 0)
        XCTAssertEqual(CurlGeometry.tapProgress(1), 1)
        // Two frames in, the page has visibly moved; the last frames hardly move it.
        XCTAssertGreaterThan(CurlGeometry.tapProgress(2.0 / 41), 0.015)
        XCTAssertLessThan(1 - CurlGeometry.tapProgress(40.0 / 41), 0.005)
        var last: CGFloat = 0
        for step in 1 ... 100 {
            let now = CurlGeometry.tapProgress(CGFloat(step) / 100)
            XCTAssertGreaterThanOrEqual(now, last)
            last = now
        }
    }

    // MARK: Dragging

    func testADragAcrossTheScreenTurnsThePageRightOver() {
        // One page on its own: from near the free edge to near the spine.
        let end = CurlGeometry.dragEndX(width: 466, spread: false)
        XCTAssertEqual(CurlGeometry.draggedEdgeX(startX: 420, fingerX: 420, width: 466, endX: end, turned: false), 466)
        XCTAssertEqual(CurlGeometry.draggedEdgeX(startX: 420, fingerX: end, width: 466, endX: end, turned: false), -466)
        // Begun in the middle of the page, it still gets there, and is halfway halfway.
        XCTAssertEqual(CurlGeometry.draggedEdgeX(startX: 250, fingerX: end, width: 466, endX: end, turned: false), -466)
        let half = CurlGeometry.draggedEdgeX(startX: 420, fingerX: (420 + end) / 2, width: 466, endX: end, turned: false)
        XCTAssertEqual(half, 0, accuracy: 0.01)
        // Dragged the wrong way, the page stays flat.
        XCTAssertEqual(CurlGeometry.draggedEdgeX(startX: 300, fingerX: 380, width: 466, endX: end, turned: false), 466)
    }

    func testAPageComingBackUnrollsAsTheFingerMovesOut() {
        XCTAssertEqual(CurlGeometry.draggedEdgeX(startX: 40, fingerX: 40, width: 466, endX: 0, turned: true), -466)
        XCTAssertEqual(CurlGeometry.draggedEdgeX(startX: 40, fingerX: 466, width: 466, endX: 0, turned: true), 466)
        XCTAssertEqual(CurlGeometry.draggedEdgeX(startX: 40, fingerX: 253, width: 466, endX: 0, turned: true), 0, accuracy: 0.01)
    }

    func testOnASpreadTheEdgeStaysUnderTheFinger() {
        // Grabbed at the free edge of the right page and carried over to the left page.
        let end = CurlGeometry.dragEndX(width: 475, spread: true)
        for finger in [475.0, 300, 0, -200] as [CGFloat] {
            let edge = CurlGeometry.draggedEdgeX(startX: 475, fingerX: finger, width: 475, endX: end, turned: false)
            XCTAssertEqual(edge, finger, accuracy: 40)
        }
    }

    func testAShortDragNeverRacesAhead() {
        // Begun close to where it would end, the turn is spread over a fair stretch of
        // screen instead of snapping over in a few points.
        let end = CurlGeometry.dragEndX(width: 466, spread: false)
        XCTAssertLessThanOrEqual(CurlGeometry.dragGain(startX: 80, width: 466, endX: end, turned: false), 5)
        XCTAssertEqual(CurlGeometry.dragGain(startX: 466, width: 475, endX: -475, turned: false), 2 * 475 / 941, accuracy: 0.001)
    }

    func testAPageLetGoKeepsItsSpeedAndComesToRest() {
        for speed in [0, 0.8, 2, 3, 9] as [CGFloat] {
            XCTAssertEqual(CurlGeometry.releaseProgress(0, startSpeed: speed), 0)
            XCTAssertEqual(CurlGeometry.releaseProgress(1, startSpeed: speed), 1, accuracy: 0.0001)
            // It leaves at the finger's speed (capped where it would overshoot)...
            let leaving = CurlGeometry.releaseProgress(0.001, startSpeed: speed) / 0.001
            XCTAssertEqual(leaving, min(speed, 3), accuracy: 0.02)
            // ...never goes back or past the end, and arrives at rest.
            var last: CGFloat = 0
            for step in 1 ... 200 {
                let now = CurlGeometry.releaseProgress(CGFloat(step) / 200, startSpeed: speed)
                XCTAssertGreaterThanOrEqual(now, last - 0.000001)
                XCTAssertLessThanOrEqual(now, 1.000001)
                last = now
            }
            XCTAssertLessThan(1 - CurlGeometry.releaseProgress(0.99, startSpeed: speed), 0.001)
        }
    }

    func testReleaseTime() {
        // A flick finishes quickly; a page let go at rest takes a moment, never long.
        XCTAssertEqual(CurlGeometry.releaseDuration(distance: 900, speed: 9000), 0.15, accuracy: 0.001)
        XCTAssertEqual(CurlGeometry.releaseDuration(distance: 40, speed: 0), 0.14, accuracy: 0.001)
        XCTAssertEqual(CurlGeometry.releaseDuration(distance: -932, speed: 0), 0.34, accuracy: 0.001)
    }

    func testReleaseDecision() {
        // Flicks go the way they were flicked.
        XCTAssertTrue(CurlGeometry.shouldTurnOver(fingerX: 440, velocityX: -900, width: 466))
        XCTAssertFalse(CurlGeometry.shouldTurnOver(fingerX: -300, velocityX: 900, width: 466))
        // Otherwise, past halfway.
        XCTAssertFalse(CurlGeometry.shouldTurnOver(fingerX: 300, velocityX: -100, width: 466))
        XCTAssertTrue(CurlGeometry.shouldTurnOver(fingerX: -100, velocityX: 50, width: 466))
    }

    func testDarkPagesGetNoSheenAndOnlyAFaintPaperTone() {
        let night = CurlLighting(theme: .night)
        let paper = CurlLighting(theme: .paper)
        // No highlight on a black page (it reads as a glow). The turning page's back gets a
        // faint tone so it can be seen at all; the shader fades it out at rest.
        XCTAssertEqual(night.sheen, 0)
        XCTAssertGreaterThan(night.backLift, 0)
        XCTAssertLessThanOrEqual(night.backLift, 0.1)
        XCTAssertGreaterThan(paper.sheen, 0)
        XCTAssertEqual(paper.backLift, 0)
    }

    func testUniformsMatchTheShaderLayout() {
        XCTAssertEqual(MemoryLayout<CurlUniforms>.stride, 96)
        XCTAssertEqual(MemoryLayout<CurlUniforms>.offset(of: \.viewSize), 32)
        XCTAssertEqual(MemoryLayout<CurlUniforms>.offset(of: \.radius), 64)
        XCTAssertEqual(MemoryLayout<CurlUniforms>.offset(of: \.shadowWidth), 92)
    }
}
