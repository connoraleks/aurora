import XCTest
@testable import Aurora

/// Arrange Home: the same cases as src/domain/home-arrangement.test.ts.
final class HomeArrangementTests: XCTestCase {
    private func keys(_ cards: [HomeCard]) -> [String] { cards.map(\.rawValue) }

    func testIsTheUsualHomeUntilArranged() {
        let home = HomeArrangement(order: [], hidden: [])
        XCTAssertEqual(home, .usual)
        XCTAssertEqual(keys(home.order), ["current", "league", "friends", "week", "also", "clubs", "next"])
        XCTAssertTrue(home.stored.order.isEmpty)
        XCTAssertTrue(home.stored.hidden.isEmpty)
        XCTAssertEqual(home.cached, "")
        XCTAssertEqual(HomeArrangement(cached: ""), .usual)
    }

    func testKeepsTheReadersOrder() {
        let home = HomeArrangement(
            order: ["clubs", "shop", "current", "clubs", "week", "also", "next", "friends", "league"],
            hidden: ["also", "also", "nope"]
        )
        XCTAssertEqual(keys(home.order), ["clubs", "current", "week", "also", "next", "friends", "league"])
        XCTAssertEqual(keys(home.hidden), ["also"])
        XCTAssertFalse(home.isUsualOrder)
        XCTAssertEqual(keys(home.shown), ["clubs", "current", "week", "next", "friends", "league"])
        XCTAssertEqual(home.stored.order, keys(home.order))
        XCTAssertEqual(home.stored.hidden, ["also"])
    }

    func testACardNeverPlacedFollowsItsUsualNeighbor() {
        XCTAssertEqual(
            keys(HomeArrangement(order: ["clubs", "week", "current", "next", "friends"], hidden: []).order),
            ["clubs", "week", "also", "current", "league", "next", "friends"]
        )
        XCTAssertEqual(
            keys(HomeArrangement(order: ["next", "week"], hidden: []).order),
            ["next", "week", "also", "clubs", "current", "league", "friends"]
        )
    }

    func testStoresNothingForTheUsualOrderButStillTheHiddenCards() {
        var home = HomeArrangement(order: [], hidden: ["league", "next"])
        XCTAssertTrue(home.isUsualOrder)
        XCTAssertTrue(home.stored.order.isEmpty)
        XCTAssertEqual(home.stored.hidden, ["league", "next"])
        // Hidden cards are stored in the order they stand on Home.
        home.hidden = [.next, .league]
        XCTAssertEqual(home.stored.hidden, ["league", "next"])
    }

    func testRemembersTheArrangementOnTheDevice() {
        let home = HomeArrangement(order: ["clubs", "current", "week", "also", "next", "friends", "league"], hidden: ["also"])
        XCTAssertEqual(home.cached, "clubs,current,week,also,next,friends,league|also")
        XCTAssertEqual(HomeArrangement(cached: home.cached), home)
        let onlyHidden = HomeArrangement(order: [], hidden: ["next"])
        XCTAssertEqual(onlyHidden.cached, "|next")
        XCTAssertEqual(HomeArrangement(cached: "|next"), onlyHidden)
        XCTAssertEqual(HomeArrangement(cached: "nonsense|,,"), .usual)
    }

    func testCountsTheShortStripsThatOpenHome() {
        XCTAssertEqual(HomeArrangement.stripCount([.league, .friends, .current, .week]), 2)
        XCTAssertEqual(HomeArrangement.stripCount([.friends, .current, .league]), 1)
        XCTAssertEqual(HomeArrangement.stripCount([.current, .friends]), 0)
        XCTAssertEqual(HomeArrangement.stripCount([.friends]), 1)
        XCTAssertEqual(HomeArrangement.stripCount([]), 0)
    }

    func testPutsTheBookFirst() {
        XCTAssertEqual(
            HomeArrangement.lead([.current, .league, .friends, .week, .also, .clubs, .next]),
            HomeArrangement.Lead(strips: [.league, .friends], side: .week, rest: [.also, .clubs, .next])
        )
        XCTAssertEqual(
            HomeArrangement.lead([.current, .friends, .also, .next]),
            HomeArrangement.Lead(strips: [.friends], side: .also, rest: [.next])
        )
        // A full-width card can't sit beside the book.
        XCTAssertEqual(
            HomeArrangement.lead([.current, .next, .week]),
            HomeArrangement.Lead(strips: [], side: nil, rest: [.next, .week])
        )
        XCTAssertEqual(HomeArrangement.lead([.current]), HomeArrangement.Lead(strips: [], side: nil, rest: []))
        // Another card first: Home keeps the news on top.
        XCTAssertNil(HomeArrangement.lead([.friends, .current, .week]))
        XCTAssertNil(HomeArrangement.lead([.week, .current]))
        XCTAssertNil(HomeArrangement.lead([]))
    }

    func testPairsCardsUpInRows() {
        XCTAssertEqual(HomeArrangement.rows([.current, .week, .also, .clubs, .next]), [[.current, .week], [.also, .clubs], [.next]])
        XCTAssertEqual(HomeArrangement.rows([.current, .also, .clubs, .next]), [[.current, .also], [.clubs], [.next]])
        XCTAssertEqual(
            HomeArrangement.rows([.clubs, .next, .current, .week, .friends, .also]),
            [[.clubs], [.next], [.current, .week], [.friends], [.also]]
        )
        XCTAssertEqual(HomeArrangement.rows([]), [])
    }
}
