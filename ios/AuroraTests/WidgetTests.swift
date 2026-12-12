import XCTest
@testable import Aurora

final class WidgetStreakTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    private func date(_ day: String, hour: Int = 12) -> Date {
        let start = WidgetSnapshot.Streak.dayFormatter.date(from: day)!
        return calendar.date(byAdding: .hour, value: hour, to: start)!
    }

    func testSameDayKeepsTheStreak() {
        let streak = WidgetSnapshot.Streak(current: 5, atRisk: true, day: "2026-12-09")
        XCTAssertTrue(streak.value(on: date("2026-12-09"), calendar: calendar) == (5, true))
    }

    func testReadTodaySurvivesIntoTomorrowAtRisk() {
        let streak = WidgetSnapshot.Streak(current: 5, atRisk: false, day: "2026-12-09")
        XCTAssertTrue(streak.value(on: date("2026-12-10", hour: 0), calendar: calendar) == (5, true))
    }

    func testUnreadDayBreaksAtMidnight() {
        let streak = WidgetSnapshot.Streak(current: 5, atRisk: true, day: "2026-12-09")
        XCTAssertTrue(streak.value(on: date("2026-12-10", hour: 0), calendar: calendar) == (0, false))
    }

    func testTwoDaysLaterIsBroken() {
        let streak = WidgetSnapshot.Streak(current: 5, atRisk: false, day: "2026-12-09")
        XCTAssertTrue(streak.value(on: date("2026-12-11"), calendar: calendar) == (0, false))
    }
}

final class WidgetSnapshotTests: XCTestCase {
    private func book(_ title: String) -> WidgetSnapshot.Book {
        .init(id: UUID(), bookId: UUID(), title: title, authors: [], percent: 10, remaining: nil, finishText: nil, coverFile: nil)
    }

    func testPicksTheChosenBookElseTheCurrentOne() {
        let first = book("First")
        let second = book("Second")
        let snapshot = WidgetSnapshot(reading: [first, second], goal: nil, streak: nil, updatedAt: Date())
        XCTAssertEqual(snapshot.book(id: nil), first)
        XCTAssertEqual(snapshot.book(id: second.id), second)
        // A book that's no longer being read falls back to the current one.
        XCTAssertEqual(snapshot.book(id: UUID()), first)
    }
}

final class DeepLinkTests: XCTestCase {
    func testRoutesWidgetLinks() {
        let id = UUID()
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.book(id)), .book(id))
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.stats), .stats)
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.home), .home)
    }

    func testWebLinksOpenInTheApp() {
        let id = UUID()
        XCTAssertEqual(DeepLinks.route(for: URL(string: "https://bookworms.live/join/abcde-12345")!), .join("ABCDE12345"))
        XCTAssertEqual(DeepLinks.route(for: URL(string: "https://bookworms.live/books/\(id.uuidString)")!), .book(id))
        XCTAssertNil(DeepLinks.route(for: URL(string: "https://bookworms.live/settings")!))
        XCTAssertNil(DeepLinks.route(for: URL(string: "https://example.com/join/ABCDE12345")!))
    }

    func testLeavesSignInCallbacksAlone() {
        XCTAssertNil(DeepLinks.route(for: URL(string: "aurora://auth-callback#access_token=x")!))
        XCTAssertNil(DeepLinks.route(for: URL(string: "aurora://book/not-a-uuid")!))
    }
}
