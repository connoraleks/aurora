import XCTest
@testable import Aurora

/// How often somebody can be asked to turn on notifications: twice, whatever they do.
final class PushAskTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func day(_ n: Double) -> Date { start.addingTimeInterval(n * 86_400) }
    private func shown(_ ask: PushAsk, on n: Double) -> [PushAsk.Place] {
        PushAsk.Place.allCases.filter { ask.shows(at: $0, now: day(n), calendar: calendar) }
    }

    func testLeavesHomeForABetterPlaceAndKeepsItsDays() {
        var ask = PushAsk()
        ask.seen(at: .home, now: day(0), calendar: calendar)
        XCTAssertEqual(shown(ask, on: 0), PushAsk.Place.allCases)
        ask.seen(at: .chat, now: day(0.1), calendar: calendar)
        XCTAssertEqual(shown(ask, on: 0.1), [.chat])
        // One card, seen on three days in all.
        for n in [1.0, 2] { ask.seen(at: .chat, now: day(n), calendar: calendar) }
        XCTAssertEqual(shown(ask, on: 2.1), [.chat])
        XCTAssertEqual(shown(ask, on: 3), [])
    }

    func testOnlyOnePlaceShowsTheCard() {
        var ask = PushAsk()
        XCTAssertEqual(shown(ask, on: 0), PushAsk.Place.allCases)
        ask.seen(at: .club, now: day(0), calendar: calendar)
        XCTAssertEqual(shown(ask, on: 0), [.club])
        ask.seen(at: .home, now: day(1), calendar: calendar)
        XCTAssertEqual(shown(ask, on: 1), [.club])
    }

    func testNotNowIsNotNowEverywhereForTwoWeeks() {
        var ask = PushAsk()
        ask.seen(at: .home, now: day(0), calendar: calendar)
        ask.notNow(at: day(0))
        XCTAssertEqual(shown(ask, on: 0), [])
        XCTAssertEqual(shown(ask, on: 13), [])
        // Then once more, where the club is, and never on Home.
        XCTAssertEqual(shown(ask, on: 14), [.club, .vote, .chat])
        XCTAssertTrue(ask.isLast)
    }

    func testTheSecondNoIsForGood() {
        var ask = PushAsk()
        ask.notNow(at: day(0))
        ask.seen(at: .vote, now: day(20), calendar: calendar)
        ask.notNow(at: day(20))
        XCTAssertEqual(shown(ask, on: 21), [])
        XCTAssertEqual(shown(ask, on: 4000), [])
    }

    func testACardNobodyAnswersGoesAwayAfterThreeDays() {
        var ask = PushAsk()
        for n in [0.0, 0.1, 1, 5] { ask.seen(at: .home, now: day(n), calendar: calendar) }
        // Still there later on its third day.
        XCTAssertTrue(ask.shows(at: .home, now: day(5.1), calendar: calendar))
        XCTAssertEqual(shown(ask, on: 6), [])
        XCTAssertEqual(shown(ask, on: 18), [])
        XCTAssertEqual(shown(ask, on: 19), [.club, .vote, .chat])
        for n in [19.0, 20, 21] { ask.seen(at: .club, now: day(n), calendar: calendar) }
        XCTAssertEqual(shown(ask, on: 22), [])
        XCTAssertEqual(shown(ask, on: 4000), [])
    }

    func testRemembersAndCountsTheOldCardsNo() throws {
        let name = "PushAskTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.removePersistentDomain(forName: name)
        XCTAssertEqual(PushAsk.saved(in: defaults), PushAsk())
        // One of the two is used, and the other waits for a club.
        defaults.set(true, forKey: "aurora.push.promptDismissed")
        var ask = PushAsk.saved(in: defaults)
        XCTAssertTrue(ask.isLast)
        XCTAssertEqual(shown(ask, on: 0), [.club, .vote, .chat])
        ask.notNow(at: day(0))
        ask.save(in: defaults)
        XCTAssertEqual(PushAsk.saved(in: defaults), ask)
        XCTAssertEqual(shown(PushAsk.saved(in: defaults), on: 4000), [])
    }
}
