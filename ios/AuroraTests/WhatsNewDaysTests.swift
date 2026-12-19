import XCTest
@testable import Aurora

/// "What's new" shows each date once, with that day's updates under it.
final class WhatsNewDaysTests: XCTestCase {
    private func release(_ id: String, _ day: String, _ titles: [String]) -> WhatsNewRelease {
        let liveAt = try! Date.ISO8601FormatStyle().parse("\(day)T17:00:00Z")
        let items = titles.map { WhatsNewItem(title: $0, how: "", icon: "star", action: nil) }
        return WhatsNewRelease(id: id, liveAt: liveAt, items: items)
    }

    func testUpdatesOnTheSameDayShareOneDate() {
        let days = WhatsNewRelease.byDay([
            release("c", "2026-12-14", ["Quotes"]),
            release("b", "2026-12-14", ["Bookcase"]),
            release("a", "2026-12-12", ["Library"]),
        ])
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].items.map(\.title), ["Quotes", "Bookcase"])
        XCTAssertEqual(days[0].id, "c")
        XCTAssertEqual(days[1].items.map(\.title), ["Library"])
    }

    func testDifferentDaysStayApart() {
        let days = WhatsNewRelease.byDay([release("b", "2026-12-15", ["One"]), release("a", "2026-12-13", ["Two"])])
        XCTAssertEqual(days.map(\.id), ["b", "a"])
        XCTAssertEqual(WhatsNewRelease.byDay([]).count, 0)
    }
}
