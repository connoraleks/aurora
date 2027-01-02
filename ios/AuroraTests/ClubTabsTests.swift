import XCTest
@testable import Aurora

/// A club's three tabs and the covers over them: the same cases as src/domain/club-tabs.test.ts.
final class ClubTabsTests: XCTestCase {
    private typealias When = ClubPastBooks.When

    private func book(_ title: String, cover: Bool = true) -> SpaceBook {
        SpaceBook(id: UUID(), title: title, authors: [], coverUrl: cover ? "https://example.com/a.jpg" : nil)
    }
    private func many(_ from: String, _ n: Int) -> [SpaceBook] { (0 ..< n).map { book("\(from) \($0)") } }

    func testWhatWaitsOnReading() {
        XCTAssertEqual(ClubTabs.readingWaits(chat: 0, yourVote: false, comments: 0, reports: 0), 0)
        XCTAssertEqual(ClubTabs.readingWaits(chat: 2, yourVote: true, comments: 3, reports: 1), 7)
    }

    func testTheRowToTheClubsBooks() {
        XCTAssertTrue(ClubTabs.booksRow(upNext: "Emma", finished: 3) == ("Up next", "Emma"))
        XCTAssertTrue(ClubTabs.booksRow(upNext: nil, finished: 3) == ("Books", "3 finished"))
        XCTAssertTrue(ClubTabs.booksRow(upNext: nil, finished: 0) == ("Books", "Up next and past books"))
    }

    func testWhoLeadsTheWeek() {
        let ana = UUID(), me = UUID()
        let nameOf = { (id: UUID) in id == me ? "You" : "Ana" }
        func row(_ id: UUID, _ days: Int) -> BoardRow { BoardRow(userId: id, daysThisWeek: days, booksThisYear: 0, streak: 0) }
        XCTAssertEqual(ClubTabs.leaderLine([row(ana, 5), row(me, 2)], nameOf: nameOf), "Ana read on 5 days this week")
        XCTAssertEqual(ClubTabs.leaderLine([row(me, 1)], nameOf: nameOf), "You read on 1 day this week")
        XCTAssertEqual(ClubTabs.leaderLine([], nameOf: nameOf), "Nobody has read yet this week")
        XCTAssertEqual(ClubTabs.leaderLine([row(ana, 0)], nameOf: nameOf), "Nobody has read yet this week")
    }

    // MARK: The covers across the header

    func testTheCoversStartWithWhatTheClubReadTogether() {
        let finished = many("Read", 2), now = book("Now"), next = book("Next"), shared = many("Shared", 3)
        XCTAssertEqual(ClubTabs.banner(finished: finished, current: now, upNext: [next], shared: shared), finished + [now, next] + shared)
        XCTAssertEqual(ClubTabs.banner(finished: many("Read", 9), shared: many("Shared", 9)).count, FavoriteBooks.bannerMax)
    }

    func testLessThanARowOfCoversStaysPlain() {
        XCTAssertEqual(ClubTabs.banner(), [])
        XCTAssertEqual(ClubTabs.banner(finished: many("Read", 4)), [])
        XCTAssertEqual(ClubTabs.banner(finished: many("Read", 5)).count, 5)
    }

    func testNoBookIsThereTwiceAndNoneWithoutACover() {
        let finished = many("Read", 4), shared = many("Shared", 1)
        XCTAssertEqual(ClubTabs.banner(finished: finished + [book("Bare", cover: false)], current: finished[1], upNext: [book("READ 0!")], shared: shared), finished + shared)
    }

    // MARK: Since when it reads together

    func testSinceTheFirstBookItReadBeforeItCameHere() {
        let made = "2026-12-10"
        XCTAssertEqual(ClubTabs.readingTogetherSince([When(year: 2026, month: 12), When(year: 2024, month: 9), When(year: 2024, month: 3), When()], madeOn: made), When(year: 2024, month: 3))
        XCTAssertEqual(ClubTabs.readingTogetherSince([When(year: 2026, month: 11)], madeOn: made), When(year: 2026, month: 11))
        // Somebody wasn't sure: it may have been before March.
        XCTAssertEqual(ClubTabs.readingTogetherSince([When(year: 2024, month: 3), When(year: 2024)], madeOn: made), When(year: 2024))
        // A club that started here says nothing new.
        for books in [[], [When()], [When(year: 2026, month: 12)], [When(year: 2026)], [When(year: 2027, month: 1)]] {
            XCTAssertNil(ClubTabs.readingTogetherSince(books, madeOn: made))
        }
    }

    func testAYearReadsAsAYear() {
        XCTAssertEqual(ClubTabs.sinceStat(When(year: 2024, month: 3)), BigNumber(value: 2024, label: "since March", text: "2024"))
        XCTAssertEqual(ClubTabs.sinceStat(When(year: 2024)), BigNumber(value: 2024, label: "first book", text: "2024"))
        XCTAssertNil(ClubTabs.sinceStat(When()))
    }
}
