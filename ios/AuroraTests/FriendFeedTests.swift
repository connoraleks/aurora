import XCTest
@testable import Aurora

final class FriendFeedTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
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
        let rows = FriendFeed.collapse(events, zone: utc)
        XCTAssertEqual(rows.map(\.index), [0, 4, 5])
        XCTAssertEqual(rows.map(\.gain), [6, nil, nil])
    }

    /// It used to roll over at midnight UTC: 7 PM on the East Coast, in the middle of an evening.
    func testADayEndsAtTheViewersMidnight() throws {
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let events = [
            ev(sam, dune, 40, "2026-12-31T05:10:00+00:00"), // 12:10 AM in New York
            ev(sam, dune, 30, "2026-12-31T00:20:00.123456+00:00"), // 7:20 PM
            ev(sam, dune, 25, "2026-12-30T23:40:00+00:00"), // 6:40 PM
            ev(sam, dune, 10, "2026-12-30T04:59:00+00:00"), // 11:59 PM the evening before
        ]
        let rows = FriendFeed.collapse(events, zone: newYork)
        XCTAssertEqual(rows.map(\.index), [0, 1, 3])
        XCTAssertEqual(rows.map(\.gain), [10, 20, nil])
        let saves = [save(sam, dune, "2026-12-31T00:20:00Z"), save(sam, dune, "2026-12-30T23:40:00Z")]
        XCTAssertEqual(FriendFeed.collapseQuotes(saves, zone: newYork).map(\.count), [2])
        XCTAssertEqual(FriendFeed.collapseQuotes(saves, zone: utc).map(\.count), [1, 1])
    }

    func testDropsBackwardDaysButKeepsTheFinish() {
        let events = [
            ev(connor, dcc, 58, "2026-12-13T04:00:00Z"),
            ev(connor, dcc, 60, "2026-12-12T20:00:00Z"),
            ev(kit, dune, 100, "2026-12-13T04:00:00Z"),
            ev(kit, dune, 100, "2026-12-12T04:00:00Z"),
            ev(kit, dune, 90, "2026-12-11T04:00:00Z"),
        ]
        XCTAssertEqual(FriendFeed.collapse(events, zone: utc).map(\.index), [1, 3, 4])
    }

    func testAFinishWithACardStepsAside() {
        let events = [
            ev(connor, dcc, 100, "2026-12-13T04:00:00Z"),
            ev(sam, piranesi, 100, "2026-12-13T03:00:00Z"),
            ev(connor, dune, 40, "2026-12-13T02:00:00Z"),
            ev(sam, dune, 100, "2026-12-12T02:00:00Z"),
        ]
        // Connor's finish of DCC and Sam's of Dune show as cards. Sam's finish of Piranesi has
        // none (the copy went back to Reading, say), and progress is never a card.
        let kept = FriendFeed.withoutCardFinishes(events, cards: [(userId: connor, bookId: dcc), (userId: sam, bookId: dune), (userId: connor, bookId: dune)])
        XCTAssertEqual(kept, [1, 2])
        XCTAssertEqual(FriendFeed.withoutCardFinishes(events, cards: []), [0, 1, 2, 3])
    }

    func testLimitAndLabels() {
        let events = (0..<30).map { _ in ev(UUID(), dcc, 10, "2026-12-13T04:00:00Z") }
        XCTAssertEqual(FriendFeed.collapse(events, limit: 5).count, 5)
        XCTAssertEqual(FriendFeed.gainLabel(9.6, percent: 50), "+9%")
        XCTAssertNil(FriendFeed.gainLabel(0.4, percent: 50))
        XCTAssertNil(FriendFeed.gainLabel(nil, percent: 50))
        XCTAssertNil(FriendFeed.gainLabel(12, percent: 100))
    }

    // MARK: Saved quotes

    private func save(_ user: UUID?, _ book: UUID?, _ at: String) -> FriendFeed.QuoteSave {
        FriendFeed.QuoteSave(createdAt: at, userId: user, bookId: book)
    }

    func testQuoteSavesBecomeOneRowPerFriendBookAndDayWithACount() {
        let saves = [
            save(sam, dune, "2026-12-13T21:00:00Z"),
            save(kit, dune, "2026-12-13T20:30:00Z"),
            save(sam, dune, "2026-12-13T20:00:00Z"),
            save(sam, piranesi, "2026-12-13T19:00:00Z"),
            save(sam, dune, "2026-12-12T23:00:00Z"),
        ]
        let rows = FriendFeed.collapseQuotes(saves, zone: utc)
        XCTAssertEqual(rows.map(\.index), [0, 1, 3, 4])
        XCTAssertEqual(rows.map(\.count), [2, 1, 1, 1])
    }

    func testQuoteSavesSkipHiddenPeopleAndBooksAndStopAtTheLimit() {
        XCTAssertTrue(FriendFeed.collapseQuotes([save(nil, dune, "2026-12-13T21:00:00Z"), save(sam, nil, "2026-12-13T21:00:00Z")]).isEmpty)
        let people = (0..<10).map { _ in UUID() }
        let many = (0..<30).map { save(people[$0 % 10], dcc, "2026-12-13T04:00:00Z") }
        let rows = FriendFeed.collapseQuotes(many, limit: 5)
        XCTAssertEqual(rows.count, 5)
        // Later saves still count toward the rows that made it.
        XCTAssertEqual(rows.first?.count, 3)
        XCTAssertEqual(FriendFeed.quoteVerb(1), "saved a quote from")
        XCTAssertEqual(FriendFeed.quoteVerb(3), "saved 3 quotes from")
    }
}
