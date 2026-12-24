import SwiftUI
import XCTest
@testable import Aurora

/// A second tap on a tab: back to its first screen, then to the top (mirrors `tabTap` in
/// src/domain/nav.test.ts).
@MainActor final class TabReselectTests: XCTestCase {
    func testEachTabCountsItsOwnTaps() {
        let taps = TabReselect()
        taps.reselect(.shelf)
        taps.reselect(.shelf)
        taps.reselect(.search)
        XCTAssertEqual(taps.count(.shelf), 2)
        XCTAssertEqual(taps.count(.search), 1)
        XCTAssertEqual(taps.count(.home), 0)
    }

    func testSystemTabBarTapsAreCountedApart() {
        let taps = TabReselect()
        taps.systemTap(.search)
        XCTAssertEqual(taps.systemCount(.search), 1)
        XCTAssertEqual(taps.count(.search), 0)
    }

    func testTopCountsTheBarsAboveThePage() {
        XCTAssertTrue(TabTop.isAtTop(offset: -116, topInset: 116))
        XCTAssertTrue(TabTop.isAtTop(offset: -115.5, topInset: 116))
        XCTAssertFalse(TabTop.isAtTop(offset: 0, topInset: 116))
        // Pulled past the top.
        XCTAssertTrue(TabTop.isAtTop(offset: -180, topInset: 116))
    }

    func testAPageScrolledDownGoesToItsTop() {
        let (page, content) = scrolledPage(to: 900)
        TabTop.go(from: content, atTop: { XCTFail("not at the top yet") })
        let arrived = expectation(description: "at the top")
        Task {
            for _ in 0..<40 where page.contentOffset.y > 0.5 { try? await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(page.contentOffset.y, -page.adjustedContentInset.top, accuracy: 0.5)
            arrived.fulfill()
        }
        wait(for: [arrived], timeout: 4)
    }

    func testTheGlideIsOneCurveFromStartToTop() {
        XCTAssertEqual(TopGlide.position(from: 900, to: 0, progress: 0), 900)
        XCTAssertEqual(TopGlide.position(from: 900, to: 0, progress: 0.5), 450, accuracy: 0.01)
        XCTAssertEqual(TopGlide.position(from: 900, to: 0, progress: 1), 0)
        // Past the end, and before the start, it stays at the ends.
        XCTAssertEqual(TopGlide.position(from: 900, to: -58, progress: 3), -58)
        XCTAssertEqual(TopGlide.position(from: 900, to: -58, progress: -1), 900)
        // It only ever moves toward the top: no step back, no standing still mid-way.
        let steps = (0...20).map { TopGlide.position(from: 394, to: -82, progress: Double($0) / 20) }
        XCTAssertTrue(zip(steps, steps.dropFirst()).allSatisfy { $1 < $0 })
    }

    func testTheGlideFollowsATopThatMoves() {
        // The title bar coming back on the way up: 58 more points above the page. The page
        // is placed frame by frame, so the test plays the frames itself.
        let (page, _) = scrolledPage(to: 394)
        let glide = TopGlide(page: page, animated: true)
        XCTAssertTrue(glide.step(now: 10))
        XCTAssertEqual(page.contentOffset.y, 394, accuracy: 0.5)
        var last = page.contentOffset.y
        for frame in 1...21 {
            // The bar grows over the first half of the glide, as it did in the simulator.
            page.contentInset.top = min(58, CGFloat(frame) * 6)
            XCTAssertTrue(glide.step(now: 10 + Double(frame) * TopGlide.duration / 21))
            // Never a step back down (half a point of slack for how the page rounds).
            XCTAssertLessThanOrEqual(page.contentOffset.y, last + 0.5, "frame \(frame) went back down")
            if frame == 11 { XCTAssertLessThan(page.contentOffset.y, 250, "half-way, and well on its way") }
            last = page.contentOffset.y
        }
        XCTAssertEqual(page.contentOffset.y, -58, accuracy: 0.5)
        // Landed: it keeps to the top while the bar settles, then ends.
        page.contentInset.top = 64
        XCTAssertTrue(glide.step(now: 10 + TopGlide.duration + 0.1))
        XCTAssertEqual(page.contentOffset.y, -64, accuracy: 0.5)
        XCTAssertFalse(glide.step(now: 10 + TopGlide.duration + TopGlide.settle + 0.01))
    }

    func testWithReduceMotionThePageIsThereAtOnce() {
        let (page, _) = scrolledPage(to: 900)
        let glide = TopGlide(page: page, animated: false)
        XCTAssertTrue(glide.step(now: 5))
        XCTAssertEqual(page.contentOffset.y, 0, accuracy: 0.5)
    }

    func testTheTitleBarIsHeldOpenOnlyForTheGlide() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("the title bar minimizes from iOS 27") }
        // Placed frame by frame, the page didn't bring its minimized bar back, and it landed
        // with the big title still hidden.
        let (page, _) = scrolledPage(to: 900)
        let screen = UIViewController()
        screen.view.addSubview(page)
        screen.navigationItem.navigationBarMinimization.minimizationBehavior = .onScrollDown
        window?.rootViewController = UINavigationController(rootViewController: screen)
        window?.layoutIfNeeded()
        let glide = TopGlide(page: page, animated: true)
        glide.begin()
        XCTAssertEqual(screen.navigationItem.navigationBarMinimization.minimizationBehavior, .never)
        XCTAssertEqual(page.contentOffset.y, 900, accuracy: 0.5, "the bar coming back doesn't move the page")
        glide.stop()
        XCTAssertEqual(screen.navigationItem.navigationBarMinimization.minimizationBehavior, .onScrollDown)
    }

    func testAPageAtItsTopStaysPut() {
        let (page, content) = scrolledPage(to: 0)
        TabTop.go(from: content, atTop: nil)
        XCTAssertEqual(page.contentOffset.y, 0)
    }

    func testAPageAtItsTopRunsWhatComesNext() {
        let (_, content) = scrolledPage(to: 0)
        var ran = false
        TabTop.go(from: content, atTop: { ran = true })
        XCTAssertTrue(ran)
    }

    private var window: UIWindow?

    private func scrolledPage(to y: CGFloat) -> (UIScrollView, UIView) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 700))
        let page = UIScrollView(frame: window.bounds)
        page.contentInsetAdjustmentBehavior = .never
        page.contentSize = CGSize(width: 400, height: 3000)
        let content = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 3000))
        page.addSubview(content)
        window.addSubview(page)
        window.isHidden = false
        page.contentOffset.y = y
        self.window = window
        return (page, content)
    }
}
