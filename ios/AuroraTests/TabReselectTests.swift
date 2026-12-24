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
        // Animated: the page is on its way there or there already.
        let arrived = expectation(description: "at the top")
        Task {
            for _ in 0..<40 where page.contentOffset.y > 0.5 { try? await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(page.contentOffset.y, -page.adjustedContentInset.top, accuracy: 0.5)
            arrived.fulfill()
        }
        wait(for: [arrived], timeout: 4)
    }

    func testTheGlideFollowsATopThatMoves() {
        // The title bar coming back on the way up: 58 more points above the page.
        let (page, content) = scrolledPage(to: 900)
        TabTop.go(from: content, atTop: nil)
        let arrived = expectation(description: "at the new top")
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            page.contentInset.top = 58
            for _ in 0..<60 where page.contentOffset.y > -57.5 { try? await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(page.contentOffset.y, -58, accuracy: 0.5)
            arrived.fulfill()
        }
        wait(for: [arrived], timeout: 5)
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
