import CoreGraphics
import Foundation

/// The shape of a page part-way through a curl.
///
/// The sheet lies in its own space: the spine (where it's bound) along x = 0, its free edge at
/// x = width, y down. It bends around a cylinder of `radius` whose axis is the line through
/// `axisPoint` across `normal`. Points behind the axis lie flat; points past it wrap over the
/// cylinder, and past half its circumference lie flat again on top, turned over, heading back
/// towards the spine. The shader in PageCurl.metal does the same per vertex.
struct CurlState: Equatable {
    var axisPoint: CGPoint
    /// Unit vector across the axis, pointing towards the free edge.
    var normal: CGVector
    var radius: CGFloat

    /// How far a point of the flat sheet is past the axis (negative: not bent).
    func distancePastAxis(_ point: CGPoint) -> CGFloat {
        (point.x - axisPoint.x) * normal.dx + (point.y - axisPoint.y) * normal.dy
    }

    /// Where a point of the flat sheet ends up: x and y in the sheet's space, and z its height
    /// above the page beneath. Mirrors `sheetVertex` in PageCurl.metal.
    func deform(_ point: CGPoint) -> (x: CGFloat, y: CGFloat, z: CGFloat) {
        let s = distancePastAxis(point)
        guard s > 0 else { return (point.x, point.y, 0) }
        let r = max(radius, 0.001)
        let baseX = point.x - s * normal.dx
        let baseY = point.y - s * normal.dy
        if s < .pi * r {
            let angle = s / r
            let along = r * sin(angle)
            return (baseX + normal.dx * along, baseY + normal.dy * along, r * (1 - cos(angle)))
        }
        let back = s - .pi * r
        return (baseX - normal.dx * back, baseY - normal.dy * back, 2 * r)
    }
}

enum CurlGeometry {
    /// The steepest the fold may lean from upright, like a real page held at its spine.
    static let maxTilt: CGFloat = 50 * .pi / 180

    /// The bend's radius when a page is well under way, for a page of this width.
    static func baseRadius(width: CGFloat) -> CGFloat {
        min(70, max(24, width * 0.14))
    }

    /// The curl that brings the point of the free edge at height `grabY` to `finger`, like
    /// folding paper: the fold runs halfway between the two, set back by the bend.
    ///
    /// `finger.x` runs from `width` (the page lying flat) to `-width` (turned right over
    /// onto the far side of the spine). The bend is small as the page lifts, fullest mid-turn
    /// and flattens out as the page lands. The spine never comes loose: the fold leans less
    /// when it would otherwise cross x = 0 on the page.
    ///
    /// The shape changes smoothly with the finger everywhere, the two ends included: the bend
    /// and the fold's lean both grow from nothing, with no corners in how fast. A turn that
    /// moves the finger evenly then moves the page evenly; a corner there shows as a stutter,
    /// and a jump at the start or the end as a pop.
    static func state(finger: CGPoint, grabY: CGFloat, size: CGSize) -> CurlState {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        let edge = CGPoint(x: width, y: min(max(grabY, 0), height))
        let fx = min(max(finger.x, -width), width)
        let fy = min(max(finger.y, -height * 0.25), height * 1.25)
        var dx = edge.x - fx
        var dy = edge.y - fy
        var distance = (dx * dx + dy * dy).squareRoot()

        let lifting = smooth(distance / (width * 0.4))
        let landing = smooth((fx + width) / (width * 0.8))
        let radius = max(0.1, baseRadius(width: width) * lifting * landing)

        // A page can't reach further than its own width past the spine: past that, the edge
        // goes as far as it can towards the finger.
        let reachable = max(0, 2 * width - .pi * radius)
        if distance > reachable {
            dx *= reachable / distance
            dy *= reachable / distance
            distance = reachable
        }

        // Which way the fold faces: from the finger to the grabbed edge point, leaning no more
        // than `maxTilt`, and never back towards the spine. A page only just lifted hardly
        // leans at all: that close to the edge the direction to the finger swings right round
        // with a point of movement, and the page's corners would swing with it.
        var angle = distance < 0.001 ? 0 : atan2(dy, max(dx, 0))
        angle = min(max(angle, -maxTilt), maxTilt) * smooth(distance / (width * 0.3))

        func curl(_ angle: CGFloat) -> CurlState {
            let normal = CGVector(dx: cos(angle), dy: sin(angle))
            // Set back so the grabbed point, wrapped over the bend, lands on the finger.
            let reach = (distance + .pi * radius) / 2
            let axis = CGPoint(x: edge.x - normal.dx * reach, y: edge.y - normal.dy * reach)
            return CurlState(axisPoint: axis, normal: normal, radius: radius)
        }
        func attached(_ state: CurlState) -> Bool {
            state.distancePastAxis(CGPoint(x: 0, y: 0)) <= 0.001
                && state.distancePastAxis(CGPoint(x: 0, y: height)) <= 0.001
        }

        let leaning = curl(angle)
        if attached(leaning) { return leaning }
        // Lean less, as little less as keeps the spine flat.
        var low: CGFloat = 0
        var high: CGFloat = 1
        for _ in 0 ..< 18 {
            let mid = (low + high) / 2
            if attached(curl(angle * mid)) { low = mid } else { high = mid }
        }
        return curl(angle * low)
    }

    /// 0 to 1 with no corner at either end (and flat outside them).
    static func smooth(_ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    // MARK: - Moving the page

    /// How far through a tap's turn the page is at `t` (0 to 1 of its time): away at once,
    /// so the tap is answered within a frame or two, then easing down onto the page beneath.
    static func tapProgress(_ t: CGFloat) -> CGFloat {
        smooth(pow(min(1, max(0, t)), 0.8))
    }

    /// How far a page let go of has gone at `t` (0 to 1 of its time) on its way over or back.
    /// It carries on at the speed the finger left it with (`startSpeed`, in whole journeys
    /// per whole time) and eases to rest, never overshooting.
    static func releaseProgress(_ t: CGFloat, startSpeed: CGFloat) -> CGFloat {
        let t = min(1, max(0, t))
        let m = min(3, max(0, startSpeed))
        return m * (t * t * t - 2 * t * t + t) + (3 * t * t - 2 * t * t * t)
    }

    /// How long a page let go of takes to finish: `distance` to go, at `speed` points a
    /// second towards where it's going. Quick when flicked, never sluggish.
    static func releaseDuration(distance: CGFloat, speed: CGFloat) -> CFTimeInterval {
        min(0.34, max(0.14, Double(1.5 * abs(distance) / max(speed, 2400))))
    }

    /// Where the grabbed edge goes (`finger.x` for `state`) as a finger drags a page.
    ///
    /// The turn runs from where the finger went down to `endX`, the place the finger reaches
    /// with the page right over: near the spine for a page on its own (a finger can't follow
    /// the edge off the screen), the far edge of the facing page on a spread. So a drag
    /// across the screen always carries the page all the way, wherever on the page it began,
    /// and the fold stays by the finger. `turned` is a page coming back from the far side
    /// (one page on its own, going back): it unrolls from the spine as the finger moves out.
    static func draggedEdgeX(startX: CGFloat, fingerX: CGFloat, width: CGFloat, endX: CGFloat, turned: Bool) -> CGFloat {
        let width = max(width, 1)
        if turned {
            let reach = max(width - startX, width * 0.45)
            return min(width, max(-width, -width + 2 * width * (fingerX - startX) / reach))
        }
        let reach = max(startX - endX, (width - endX) * 0.45)
        return min(width, max(-width, width - 2 * width * (startX - fingerX) / reach))
    }

    /// How many points the grabbed edge moves for each point the finger does, in such a drag.
    static func dragGain(startX: CGFloat, width: CGFloat, endX: CGFloat, turned: Bool) -> CGFloat {
        let width = max(width, 1)
        let reach = turned ? max(width - startX, width * 0.45) : max(startX - endX, (width - endX) * 0.45)
        return 2 * width / reach
    }

    /// Where a dragged page is right over, for `draggedEdgeX`.
    static func dragEndX(width: CGFloat, spread: Bool) -> CGFloat {
        spread ? -width * 0.9 : width * 0.1
    }

    /// Where the fold is, from 0 (at the spine, page turned) to `width` (page flat).
    static func fold(fingerX: CGFloat, width: CGFloat) -> CGFloat {
        (min(max(fingerX, -width), width) + width) / 2
    }

    /// Whether a released page goes over (true) or falls back flat: a flick goes the way it
    /// was flicked; otherwise it goes over once the fold is past halfway.
    static func shouldTurnOver(fingerX: CGFloat, velocityX: CGFloat, width: CGFloat) -> Bool {
        if velocityX < -350 { return true }
        if velocityX > 350 { return false }
        return fold(fingerX: fingerX, width: width) < width * 0.5
    }
}
