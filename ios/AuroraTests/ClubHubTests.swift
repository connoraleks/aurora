import XCTest
@testable import Aurora

/// The club page hub's words: the same cases as src/domain/club-hub.test.ts.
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

    func testRowStatuses() {
        XCTAssertEqual(ClubHub.chat(last: "Maya: See you Saturday"), "Maya: See you Saturday")
        XCTAssertEqual(ClubHub.chat(last: nil), "Say hello to the club")
        XCTAssertEqual(ClubHub.library(count: 0, latest: nil), "Free books everyone can open")
        XCTAssertEqual(ClubHub.library(count: 1, latest: ("Dracula", "You")), "1 free book · You added Dracula")
        XCTAssertEqual(ClubHub.library(count: 6, latest: ("Frankenstein", "Ana")), "6 free books · Ana added Frankenstein")
        XCTAssertEqual(ClubHub.library(count: 2, latest: ("Emma", nil)), "2 free books · Latest: Emma")
        XCTAssertEqual(ClubHub.library(count: 2, latest: nil), "2 free books")
        XCTAssertEqual(ClubHub.reports(open: 1), "1 report to look at")
        XCTAssertEqual(ClubHub.reports(open: 2), "2 reports to look at")
        XCTAssertEqual(ClubHub.vote(title: nil, status: nil).line, "No round open")
        XCTAssertNil(ClubHub.vote(title: nil, status: nil).badge)
        XCTAssertEqual(ClubHub.vote(title: nil, status: nil, lists: 3).line, "No round open: see what the club wants")
        XCTAssertEqual(ClubHub.vote(title: "Spring", status: "voting").line, "Spring: voting open")
        XCTAssertEqual(ClubHub.vote(title: "Spring", status: "voting").badge, "Vote")
        XCTAssertEqual(ClubHub.vote(title: "Spring", status: "nominating").line, "Spring: nominations open")
        XCTAssertEqual(ClubHub.vote(title: "Spring", status: "nominating").badge, "Nominate")

        XCTAssertEqual(ClubHub.polls(open: 0), "Ask the club a question")
        XCTAssertEqual(ClubHub.polls(open: 1), "1 open poll")
        XCTAssertEqual(ClubHub.polls(open: 2), "2 open polls")

        XCTAssertEqual(ClubHub.wishlists(overlaps: 3, top: "Dune", lists: 4), "3 books on 2+ lists, top: Dune")
        XCTAssertEqual(ClubHub.wishlists(overlaps: 0, top: nil, lists: 1), "1 list brought")
        XCTAssertEqual(ClubHub.wishlists(overlaps: 0, top: nil, lists: 3), "3 lists: see what everyone wants to read")
        XCTAssertEqual(ClubHub.wishlists(overlaps: 0, top: nil, lists: 0), "Bring your wishlist to find shared picks")

        XCTAssertEqual(ClubHub.meetings(shown: 0), "Nothing scheduled")
        XCTAssertEqual(ClubHub.meetings(shown: 2), "2 coming up")
        XCTAssertEqual(ClubHub.meetings(shown: 3), "3 or more coming up")

        XCTAssertEqual(ClubHub.books(upNext: "Rivers", finished: 1), "Up next: Rivers · 1 finished")
        XCTAssertEqual(ClubHub.books(upNext: nil, finished: 25), "20+ finished")
        XCTAssertEqual(ClubHub.books(upNext: nil, finished: 0), "Up next and past books")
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

    func testNoMeeting() {
        XCTAssertEqual(ClubHub.noMeeting(isAdmin: true), "Nothing scheduled. Optional.")
        XCTAssertEqual(ClubHub.noMeeting(isAdmin: false), "Nothing scheduled yet.")
    }

    func testPeople() {
        XCTAssertEqual(
            ClubHub.people(members: 4, ranked: [.init(userId: ana, days: 4), .init(userId: me, days: 2)], me: me, nameOf: name),
            "4 members · Ana leads this week"
        )
        XCTAssertEqual(ClubHub.people(members: 4, ranked: [.init(userId: me, days: 3)], me: me, nameOf: name), "4 members · You lead this week")
        XCTAssertEqual(ClubHub.people(members: 4, ranked: [.init(userId: ana, days: 2), .init(userId: me, days: 2)], me: me, nameOf: name), "4 members")
        XCTAssertEqual(ClubHub.people(members: 1, ranked: [], me: me, nameOf: name), "1 member")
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
