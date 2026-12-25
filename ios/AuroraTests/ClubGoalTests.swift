import XCTest
@testable import Aurora

/// The same cases as src/domain/club-goals.test.ts, so the app and the website read alike.
final class ClubGoalTests: XCTestCase {
    private func goal(_ kind: String = "books", target: Int = 24, progress: Int, year: Int = 2027) -> ClubGoal.Goal {
        ClubGoal.Goal(kind: kind, target: target, progress: progress, year: year)
    }

    func testReadsAsASharedNumber() {
        XCTAssertEqual(ClubGoal.title(goal(target: 60, progress: 0)), "60 books together in 2027")
        XCTAssertEqual(ClubGoal.title(goal("pages", target: 12000, progress: 0)), "12,000 pages together in 2027")
        XCTAssertEqual(ClubGoal.progressText(goal(target: 60, progress: 18)), "18 of 60 books")
        XCTAssertEqual(ClubGoal.mine("books", 1), "1 book from you")
        XCTAssertEqual(ClubGoal.mine("pages", 1250), "1,250 pages from you")
    }

    func testSuggestsABookAMonthEachOrThreeHundredPages() {
        XCTAssertEqual(ClubGoal.suggestedTarget("books", members: 5), 60)
        XCTAssertEqual(ClubGoal.suggestedTarget("books", members: 0), 12)
        XCTAssertEqual(ClubGoal.suggestedTarget("pages", members: 3), 11000)
    }

    func testCapsTheBarAtFull() {
        XCTAssertEqual(ClubGoal.fraction(goal(target: 10, progress: 15)), 1)
        XCTAssertEqual(ClubGoal.fraction(goal(target: 10, progress: 5)), 0.5)
    }

    func testPace() {
        XCTAssertEqual(ClubGoal.pace(goal(progress: 0), today: "2026-12-20").status, .upcoming)
        XCTAssertEqual(ClubGoal.pace(goal(progress: 12), today: "2027-07-02").status, .onTrack)
        let ahead = ClubGoal.pace(goal(progress: 15), today: "2027-06-30")
        XCTAssertEqual(ahead.status, .ahead)
        XCTAssertEqual(ahead.line, "3 books ahead of pace")
        let behind = ClubGoal.pace(goal(progress: 9), today: "2027-06-30")
        XCTAssertEqual(behind.status, .behind)
        XCTAssertTrue(behind.line.hasPrefix("3 books behind pace. About 2."), behind.line)
        XCTAssertEqual(ClubGoal.pace(goal("pages", target: 36500, progress: 18300), today: "2027-07-02").status, .onTrack)
        XCTAssertEqual(ClubGoal.pace(goal("pages", target: 36500, progress: 20000), today: "2027-07-02").status, .ahead)
        XCTAssertEqual(ClubGoal.pace(goal(progress: 24), today: "2027-11-01").line, "Goal reached!")
        XCTAssertEqual(ClubGoal.pace(goal(progress: 26), today: "2027-11-01").line, "Goal reached, 2 books over.")
        XCTAssertEqual(ClubGoal.pace(goal(progress: 20), today: "2028-01-03").line, "The year ended 4 books short.")
        XCTAssertEqual(ClubGoal.pace(goal(progress: 20), today: "2027-12-30").line, "4 to go, 1 day left.")
    }

    func testDecodesTheDatabaseRow() throws {
        let me = UUID()
        let json = """
        {"year":2027,"kind":"pages","target":12000,"progress":340,"members":4,"contributors":2,
         "my_amount":200,"completed_at":null,"can_edit":true,
         "leaders":[{"user_id":"\(me.uuidString)","amount":200}]}
        """
        let row = try JSONDecoder().decode(ClubGoalRow.self, from: Data(json.utf8))
        XCTAssertEqual(row.goal, ClubGoal.Goal(kind: "pages", target: 12000, progress: 340, year: 2027))
        XCTAssertEqual(row.myAmount, 200)
        XCTAssertTrue(row.canEdit)
        XCTAssertEqual(row.leaders.first?.userId, me)

        let unset = try JSONDecoder().decode(ClubGoalRow.self, from: Data("""
        {"year":2027,"kind":null,"target":null,"progress":0,"members":0,"contributors":0,
         "my_amount":null,"completed_at":null,"can_edit":false,"leaders":[]}
        """.utf8))
        XCTAssertNil(unset.goal)
        XCTAssertNil(unset.myAmount)
    }

    private func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    func testOffersNextYearsGoalInDecemberByUTC() {
        XCTAssertNil(ClubGoal.nextYear(at("2026-11-30T23:59:00Z")))
        XCTAssertEqual(ClubGoal.nextYear(at("2026-12-01T00:00:00Z")), 2027)
        XCTAssertNil(ClubGoal.nextYear(at("2027-01-01T00:00:00Z")))
        XCTAssertEqual(ClubGoal.currentYear(at("2027-01-01T00:00:00Z")), 2027)
        XCTAssertEqual(ClubGoal.ahead(ClubGoalRow(year: 2027)), "2027 starts January 1")
        XCTAssertEqual(ClubGoal.ahead(ClubGoalRow(year: 2027, kind: "pages", target: 12000)), "2027 goal: 12,000 pages")
    }

    /// The rules of getClubGoalScreen on the website.
    func testScreenShowsTheYearAskedForAndNextYearUnderThisYears() {
        let reached = ClubGoalRow(year: 2026, kind: "books", target: 24, progress: 24, canEdit: true)
        let open = ClubGoalRow(year: 2027, canEdit: true)
        let set = ClubGoalRow(year: 2027, kind: "books", target: 60)
        // Reached in December: it stays, with next year's under it.
        let screen = ClubGoalScreen(asked: nil, now: reached, next: open)
        XCTAssertEqual(screen?.row, reached)
        XCTAssertEqual(screen?.next, open)
        // Members see next year's once it is set.
        XCTAssertNil(ClubGoalScreen(asked: nil, now: reached, next: ClubGoalRow(year: 2027))?.next)
        XCTAssertEqual(ClubGoalScreen(asked: nil, now: reached, next: set)?.next, set)
        // A notification about next year's goal opens that one, and one about a goal taken down the club's goal now.
        XCTAssertEqual(ClubGoalScreen(asked: set, now: reached, next: set)?.row, set)
        XCTAssertNil(ClubGoalScreen(asked: set, now: reached, next: set)?.next)
        XCTAssertEqual(ClubGoalScreen(asked: open, now: reached, next: open)?.row, reached)
        // Not a member.
        XCTAssertNil(ClubGoalScreen(asked: nil, now: nil, next: nil))
    }

    func testLinksOpenTheGoal() {
        let club = UUID()
        XCTAssertEqual(DeepLinks.route(for: URL(string: "https://bookworms.live/goal")!), .club(.goals))
        XCTAssertEqual(
            DeepLinks.route(for: URL(string: "https://bookworms.live/clubs/\(club.uuidString.lowercased())/goal")!),
            .club(.goal(club))
        )
        XCTAssertNil(DeepLinks.route(for: URL(string: "https://bookworms.live/clubs/not-a-club/goal")!))
        XCTAssertEqual(AppNotification.destination(forPath: "/goal"), .club(.goals))
        XCTAssertEqual(AppNotification.destination(forPath: "/clubs/\(club.uuidString)/goal"), .club(.goal(club)))
        // A notification names its year.
        XCTAssertEqual(AppNotification.destination(forPath: "/clubs/\(club.uuidString)/goal?year=2026"), .club(.goal(club, year: 2026)))
        XCTAssertEqual(AppNotification.destination(forPath: "/clubs/\(club.uuidString)/goal?year=26"), .club(.goal(club)))
        XCTAssertEqual(
            DeepLinks.route(for: URL(string: "https://bookworms.live/clubs/\(club.uuidString)/goal?year=2026")!),
            .club(.goal(club, year: 2026))
        )
    }

    func testGoalNotifications() throws {
        let club = UUID()
        func note(_ data: String) throws -> AppNotification {
            let json = """
            {"id":"\(UUID().uuidString)","kind":"club_goal","club_id":"\(club.uuidString)","data":\(data),
             "created_at":"2026-12-13T00:00:00Z","updated_at":"2026-12-13T00:00:00Z","read_at":null}
            """
            return try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
        }
        let set = try note(#"{"actor_name":"Ana","club_name":"Night Owls","goal_event":"set","year":2027,"goal_kind":"books","target":60}"#)
        XCTAssertEqual(set.text().title, "Ana set a 2027 goal for Night Owls")
        XCTAssertEqual(set.text().body, "60 books together in 2027. Everything you read counts.")
        XCTAssertEqual(set.destination, .club(.goal(club, year: 2027)))
        let reached = try note(#"{"club_name":"Night Owls","goal_event":"reached","year":2027,"goal_kind":"pages","target":12000}"#)
        XCTAssertEqual(reached.text().title, "Night Owls reached its 2027 goal")
        XCTAssertEqual(reached.text().body, "12,000 pages together in 2027. Well read, everyone.")
    }

    /// Someone made you a club's owner (mirrors src/domain/notifications.test.ts).
    func testNewOwnerNotification() throws {
        let club = UUID()
        func note(_ data: String) throws -> AppNotification {
            let json = """
            {"id":"\(UUID().uuidString)","kind":"club_owner","club_id":"\(club.uuidString)","data":\(data),
             "created_at":"2026-12-24T00:00:00Z","updated_at":"2026-12-24T00:00:00Z","read_at":null}
            """
            return try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
        }
        let handed = try note(#"{"actor_name":"Connor","club_name":"Night Owls"}"#)
        XCTAssertEqual(handed.text().title, "Connor made you the owner of Night Owls")
        XCTAssertEqual(handed.text().body, "You can choose its admins and change anything in Club settings.")
        XCTAssertEqual(handed.destination, .club(.club(club)))
        // Inherited from someone who deleted their account: nobody to name.
        XCTAssertEqual(try note(#"{"club_name":"Night Owls"}"#).text().title, "You're now the owner of Night Owls")
    }
}
