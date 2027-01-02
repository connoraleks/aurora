import XCTest
@testable import Aurora

/// The words on the club's page: the same cases as src/domain/club-hub.test.ts.
final class ClubHubTests: XCTestCase {
    private let me = UUID()
    private let ana = UUID()
    private let leo = UUID()
    private func name(_ id: UUID) -> String { id == ana ? "Ana" : id == leo ? "Leo" : "Sam" }

    func testStanding() {
        XCTAssertEqual(ClubHub.standing([], me: me, nameOf: name), "Nobody has logged progress yet")
        XCTAssertEqual(
            ClubHub.standing([.init(userId: ana, percent: 71.9), .init(userId: me, percent: 42.6)], me: me, nameOf: name),
            "You're at 42% · Ana leads at 71%"
        )
        XCTAssertEqual(
            ClubHub.standing([.init(userId: me, percent: 80), .init(userId: leo, percent: 10)], me: me, nameOf: name),
            "You're in the lead at 80%"
        )
        XCTAssertEqual(ClubHub.standing([.init(userId: ana, percent: 100)], me: me, nameOf: name), "Ana has finished")
        XCTAssertEqual(
            ClubHub.standing([.init(userId: me, percent: 100), .init(userId: ana, percent: 100)], me: me, nameOf: name),
            "You've finished"
        )
    }

    func testTileStatuses() {
        XCTAssertEqual(ClubHub.chat(last: "Maya: See you Saturday"), "Maya: See you Saturday")
        XCTAssertEqual(ClubHub.chat(last: nil), "Say hello")

        XCTAssertEqual(ClubHub.library(count: 0), "Free books")
        XCTAssertEqual(ClubHub.library(count: 1), "1 free book")
        XCTAssertEqual(ClubHub.library(count: 6), "6 free books")

        XCTAssertEqual(ClubHub.reports(open: 1), "1 report to look at")
        XCTAssertEqual(ClubHub.reports(open: 2), "2 reports to look at")

        XCTAssertEqual(ClubHub.vote(nil).line, "None open")
        XCTAssertFalse(ClubHub.vote(nil).yourTurn)
        var voting = ClubHub.Round(status: "voting", nominations: [.init(fromOverlap: false)])
        XCTAssertEqual(ClubHub.vote(voting).line, "Voting is open")
        XCTAssertTrue(ClubHub.vote(voting).yourTurn)
        voting.ballots = [.init()]
        XCTAssertEqual(ClubHub.vote(voting).line, "Voting is open")
        XCTAssertFalse(ClubHub.vote(voting).yourTurn)
        var nominating = ClubHub.Round(status: "nominating")
        XCTAssertEqual(ClubHub.vote(nominating).line, "Nominations open")
        XCTAssertTrue(ClubHub.vote(nominating).yourTurn)
        nominating.nominations = [.init(fromOverlap: true)]
        XCTAssertTrue(ClubHub.vote(nominating).yourTurn, "a book from the wishlists isn't one you put forward")
        nominating.nominations.append(.init(fromOverlap: false))
        XCTAssertFalse(ClubHub.vote(nominating).yourTurn)

        XCTAssertEqual(ClubHub.polls(open: 0), "None open")
        XCTAssertEqual(ClubHub.polls(open: 2), "2 open")

        XCTAssertEqual(ClubHub.wishlists(overlaps: 3, lists: 4), "3 in common")
        XCTAssertEqual(ClubHub.wishlists(overlaps: 0, lists: 1), "1 list")
        XCTAssertEqual(ClubHub.wishlists(overlaps: 0, lists: 3), "3 lists")
        XCTAssertEqual(ClubHub.wishlists(overlaps: 0, lists: 0), "Bring yours")

        XCTAssertEqual(ClubHub.meetings(next: nil), "None yet")
        // The day where the meeting is, not in UTC.
        XCTAssertEqual(ClubHub.meetings(next: ("2027-01-05T01:00:00Z", "America/New_York")), "Jan 4")

        XCTAssertEqual(ClubHub.books(upNext: "Rivers", finished: 1), "Up next: Rivers · 1 finished")
        XCTAssertEqual(ClubHub.books(upNext: nil, finished: 25), "25 finished")
        XCTAssertEqual(ClubHub.books(upNext: nil, finished: 200), "200+ finished")
        XCTAssertEqual(ClubHub.books(upNext: nil, finished: 0), "Up next and past books")
    }

    func testFinishByBesideTheBooksName() {
        XCTAssertNil(ClubHub.finishByShort(nil, today: "2026-12-27"))
        XCTAssertEqual(ClubHub.finishByShort("2027-01-01", today: "2026-12-27"), "by Jan 1 · 5 days left")
        XCTAssertEqual(ClubHub.finishByShort("2026-12-27", today: "2026-12-27"), "by Dec 27 · today")
        XCTAssertEqual(ClubHub.finishByShort("2026-12-26", today: "2026-12-27"), "by Dec 26 · 1 day ago")
    }

    func testFinishBy() {
        XCTAssertEqual(ClubHub.finishBy(nil, today: "2026-12-26"), "No date set")
        XCTAssertEqual(ClubHub.finishBy("2027-01-14", today: "2026-12-26"), "January 14 · 19 days left")
        XCTAssertEqual(ClubHub.finishBy("2026-12-27", today: "2026-12-26"), "December 27 · 1 day left")
        XCTAssertEqual(ClubHub.finishBy("2026-12-26", today: "2026-12-26"), "December 26 · today")
        XCTAssertEqual(ClubHub.finishBy("2026-12-25", today: "2026-12-26"), "December 25 · 1 day ago")
        XCTAssertEqual(ClubHub.finishBy("2026-12-20", today: "2026-12-26"), "December 20 · 6 days ago")
    }

    func testReadingSince() throws {
        let now = try XCTUnwrap(Timestamp.date("2026-12-27T17:00:00Z"))
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        func since(_ startedAt: String?) -> String? { ClubHub.readingSince(startedAt, now: now, zone: zone) }
        XCTAssertNil(since(nil))
        XCTAssertEqual(since("2026-12-27T15:00:00Z"), "Started today")
        // Still the 26th in New York.
        XCTAssertEqual(since("2026-12-27T03:00:00Z"), "Reading since December 26 · 1 day")
        XCTAssertEqual(since("2026-12-19T15:08:39.509496+00:00"), "Reading since December 19 · 8 days")
        XCTAssertEqual(since("2026-12-14T17:00:00Z"), "Reading since December 14 · 13 days")
        XCTAssertEqual(since("2026-12-13T17:00:00Z"), "Reading since December 13 · 2 weeks")
        XCTAssertEqual(since("2026-10-28T17:00:00Z"), "Reading since October 28 · 8 weeks")
        XCTAssertEqual(since("2026-10-27T17:00:00Z"), "Reading since October 27 · 2 months")
        XCTAssertEqual(since("2025-12-28T17:00:00Z"), "Reading since December 28, 2025 · 11 months")
        XCTAssertEqual(since("2025-12-27T17:00:00Z"), "Reading since December 27, 2025 · 1 year")
        // A clock that runs ahead.
        XCTAssertEqual(since("2026-12-28T17:00:00Z"), "Started today")
    }

    /// The website's new club pages open the same pages in the app.
    func testClubPagesFromLinks() {
        let club = UUID()
        let id = club.uuidString.lowercased()
        XCTAssertEqual(AppNotification.destination(forPath: "/clubs/\(id)/books"), .club(.books(club)))
        XCTAssertEqual(AppNotification.destination(forPath: "/clubs/\(id)/people"), .club(.people(club)))
        XCTAssertEqual(AppNotification.destination(forPath: "/clubs/\(id)/people#invite"), .club(.invite(club)))
        XCTAssertEqual(AppNotification.destination(forPath: "/clubs/\(id)/wishlists"), .club(.wishlists(club)))
    }
}
