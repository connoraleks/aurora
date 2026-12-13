import XCTest
@testable import Aurora

final class FriendFeedTests: XCTestCase {
    private let connor = UUID(), sam = UUID(), kit = UUID()
    private let dcc = UUID(), piranesi = UUID(), dune = UUID()

    private func ev(_ user: UUID, _ book: UUID, _ percent: Double, _ at: String) -> FriendFeed.Event {
        FriendFeed.Event(percent: percent, createdAt: at, userId: user, bookId: book)
    }

    func testOneRowPerFriendBookAndDay() {
        let events = [
            ev(connor, dcc, 66, "2026-12-13T04:00:00Z"),
            ev(connor, dcc, 75, "2026-12-13T03:59:00Z"),
            ev(connor, dcc, 76, "2026-12-13T03:50:00Z"),
            ev(connor, dcc, 71, "2026-12-13T01:00:00Z"),
            ev(sam, piranesi, 40, "2026-12-13T00:30:00Z"),
            ev(connor, dcc, 60, "2026-12-12T20:00:00Z"),
        ]
        let rows = FriendFeed.collapse(events)
        XCTAssertEqual(rows.map(\.index), [0, 4, 5])
        XCTAssertEqual(rows.map(\.gain), [6, nil, nil])
    }

    func testDropsBackwardDaysButKeepsTheFinish() {
        let events = [
            ev(connor, dcc, 58, "2026-12-13T04:00:00Z"),
            ev(connor, dcc, 60, "2026-12-12T20:00:00Z"),
            ev(kit, dune, 100, "2026-12-13T04:00:00Z"),
            ev(kit, dune, 100, "2026-12-12T04:00:00Z"),
            ev(kit, dune, 90, "2026-12-11T04:00:00Z"),
        ]
        XCTAssertEqual(FriendFeed.collapse(events).map(\.index), [1, 3, 4])
    }

    func testLimitAndLabels() {
        let events = (0..<30).map { _ in ev(UUID(), dcc, 10, "2026-12-13T04:00:00Z") }
        XCTAssertEqual(FriendFeed.collapse(events, limit: 5).count, 5)
        XCTAssertEqual(FriendFeed.gainLabel(9.6, percent: 50), "+9%")
        XCTAssertNil(FriendFeed.gainLabel(0.4, percent: 50))
        XCTAssertNil(FriendFeed.gainLabel(nil, percent: 50))
        XCTAssertNil(FriendFeed.gainLabel(12, percent: 100))
    }
}
