import XCTest
@testable import Aurora

/// The same cases as src/domain/competition.test.ts, so the app and the website read alike.
final class CompetitionTests: XCTestCase {
    private let me = UUID(), them = UUID()
    private let now = ISO8601DateFormatter().date(from: "2026-12-05T00:00:00Z")!

    private func duel(status: String = "active", metric: DuelMetric = .pages, winner: UUID? = nil) -> DuelRow {
        DuelRow(
            id: UUID(), challengerId: me, opponentId: them, metric: metric, lengthDays: 7, status: status,
            createdAt: "2026-12-01T00:00:00Z", startsAt: "2026-12-01T00:00:00Z", endsAt: "2026-12-08T00:00:00Z",
            challengerScore: 120, opponentScore: 80, winnerId: winner
        )
    }

    private func entry(rank: Int, points: Int) -> LeagueEntry {
        let id = UUID()
        return LeagueEntry(
            row: LeagueRow(weekStart: "2026-12-07", userId: id, pages: points, finishes: 0, days: 1, points: points, rank: rank, daysRank: rank),
            person: Person(id: id, username: "reader\(rank)", displayName: "Reader \(rank)", avatarUrl: nil)
        )
    }

    // MARK: League

    func testWeekLabelWithinAndAcrossMonths() {
        XCTAssertEqual(Competition.weekLabel("2026-12-07"), "Dec 7 – 13")
        XCTAssertEqual(Competition.weekLabel("2026-12-28"), "Dec 28 – Jan 3")
    }

    func testLeagueRowDetail() {
        let id = UUID()
        XCTAssertEqual(
            LeagueRow(weekStart: "2026-12-07", userId: id, pages: 340, finishes: 1, days: 5, points: 390, rank: 1, daysRank: 1).detail,
            "340 pages · 1 finish · 5 days"
        )
        XCTAssertEqual(
            LeagueRow(weekStart: "2026-12-07", userId: id, pages: 1, finishes: 0, days: 1, points: 1, rank: 1, daysRank: 1).detail,
            "1 page · 1 day"
        )
    }

    func testPodiumOnlyWhenThereWasAContest() {
        XCTAssertTrue(League(joined: true, weekStart: "2026-12-07", rows: [entry(rank: 1, points: 40)]).podium.isEmpty)
        XCTAssertTrue(League(joined: true, weekStart: "2026-12-07", rows: [entry(rank: 1, points: 0), entry(rank: 1, points: 0)]).podium.isEmpty)
        let three = League(joined: true, weekStart: "2026-12-07", rows: [entry(rank: 1, points: 90), entry(rank: 2, points: 40), entry(rank: 3, points: 0)])
        XCTAssertEqual(three.podium.count, 2)
    }

    func testLeagueRowOnFriends() {
        var row = Competition.leagueRowText(joined: true, rank: 2, points: 1340, players: 5, duelInvites: 0, duelsRunning: 0)
        XCTAssertEqual(row.title, "League · 2nd of 5 this week")
        XCTAssertEqual(row.detail, "1,340 points · Challenge a friend to a duel")
        XCTAssertFalse(row.answer)
        row = Competition.leagueRowText(joined: true, rank: 1, points: 1, players: 5, duelInvites: 0, duelsRunning: 2)
        XCTAssertEqual(row.detail, "1 point · 2 duels running")
        row = Competition.leagueRowText(joined: true, rank: 2, points: 1340, players: 5, duelInvites: 1, duelsRunning: 3)
        XCTAssertEqual(row.detail, "1,340 points · A friend challenged you to a duel")
        XCTAssertTrue(row.answer)
        row = Competition.leagueRowText(joined: true, rank: 2, points: 1340, players: 5, duelInvites: 2, duelsRunning: 0)
        XCTAssertEqual(row.detail, "1,340 points · 2 friends challenged you to a duel")
        // No friends in the league yet: points alone.
        row = Competition.leagueRowText(joined: true, rank: 1, points: 1340, players: 1, duelInvites: 0, duelsRunning: 0)
        XCTAssertEqual(row.title, "League · 1,340 points this week")
        XCTAssertEqual(row.detail, "No friends in the league yet")
        row = Competition.leagueRowText(joined: true, rank: nil, points: 0, players: 0, duelInvites: 0, duelsRunning: 0)
        XCTAssertEqual(row.title, "League · 0 points this week")
        // Before you join.
        row = Competition.leagueRowText(joined: false, rank: nil, points: 0, players: 0, duelInvites: 0, duelsRunning: 0)
        XCTAssertEqual(row.title, "League and duels")
        XCTAssertEqual(row.detail, "Join the weekly league, scored in pages read")
        row = Competition.leagueRowText(joined: false, rank: nil, points: 0, players: 0, duelInvites: 1, duelsRunning: 0)
        XCTAssertEqual(row.detail, "A friend challenged you to a duel")
    }

    func testOrdinals() {
        XCTAssertEqual([1, 2, 3, 4, 11, 12, 13, 21, 22].map(Competition.ordinal), ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd"])
    }

    // MARK: Duels

    func testDuelTitles() {
        XCTAssertEqual(Competition.duelTitle(metric: .pages, lengthDays: 7), "Most pages in a week")
        XCTAssertEqual(Competition.duelTitle(metric: .days, lengthDays: 14), "Most days read in two weeks")
        XCTAssertEqual(Competition.duelTitle(metric: .finish, lengthDays: nil, bookTitle: "Dune"), "First to finish Dune")
    }

    func testDuelScoresInTheirOwnUnit() {
        XCTAssertEqual(Competition.duelScore(.pages, 1200), "1,200 pages")
        XCTAssertEqual(Competition.duelScore(.days, 1), "1 day")
        XCTAssertEqual(Competition.duelScore(.finish, 62.5), "62%")
        XCTAssertEqual(Competition.duelScore(.finish, 100), "Finished")
    }

    func testCountdown() {
        XCTAssertEqual(Competition.timeLeft(until: now.addingTimeInterval(3 * 86_400), now: now), "3 days left")
        XCTAssertEqual(Competition.timeLeft(until: now.addingTimeInterval(5.5 * 3600), now: now), "5 hours left")
        XCTAssertEqual(Competition.timeLeft(until: now.addingTimeInterval(20 * 60), now: now), "Ends soon")
    }

    func testDuelReadsFromEitherSide() {
        let mine = duel().side(viewer: me, otherName: "Ana", now: now)
        XCTAssertEqual(mine.mine, 120)
        XCTAssertEqual(mine.theirs, 80)
        XCTAssertEqual(mine.line, "You're ahead · 3 days left")
        XCTAssertTrue(mine.iChallenged)
        let theirs = duel().side(viewer: them, otherName: "Sam", now: now)
        XCTAssertEqual(theirs.mine, 80)
        XCTAssertEqual(theirs.line, "Sam is ahead · 3 days left")
        XCTAssertEqual(theirs.otherId, me)
        XCTAssertEqual(duel(status: "pending").side(viewer: them, otherName: "Sam", now: now).line, "Sam challenged you")
        XCTAssertEqual(duel(status: "pending").side(viewer: me, otherName: "Ana", now: now).line, "Waiting for Ana to answer")
    }

    func testDuelKeepsAPrivateBooksPlaceHidden() throws {
        let json = """
        [{"id":"\(UUID().uuidString)","challenger_id":"\(me.uuidString)","opponent_id":"\(them.uuidString)","metric":"finish",
          "book_id":null,"length_days":null,"status":"active","created_at":"2026-12-01T00:00:00+00:00","starts_at":null,
          "ends_at":null,"finished_at":null,"challenger_score":40,"opponent_score":null,"winner_id":null}]
        """
        let row = try XCTUnwrap(JSONDecoder().decode([DuelRow].self, from: Data(json.utf8)).first)
        let side = row.side(viewer: me, otherName: "Ana", now: now)
        XCTAssertEqual(side.mine, 40)
        XCTAssertNil(side.theirs)
        XCTAssertEqual(side.line, "Ana keeps this book private")
        XCTAssertEqual(Competition.duelScore(.finish, side.theirs), "Private")
        // Not answered yet: no scores, and nothing to hide.
        let asked = DuelRow(id: UUID(), challengerId: me, opponentId: them, metric: .finish, status: "pending", challengerScore: nil, opponentScore: nil)
        XCTAssertEqual(asked.side(viewer: me, otherName: "Ana", now: now).theirs, 0)
    }

    func testDuelEndsGently() {
        let won = duel(status: "finished", winner: me).side(viewer: me, otherName: "Ana", now: now)
        XCTAssertEqual(won.outcome, .won)
        XCTAssertEqual(won.line, "You won")
        let lost = duel(status: "finished", winner: me).side(viewer: them, otherName: "Sam", now: now)
        XCTAssertEqual(lost.outcome, .lost)
        XCTAssertEqual(lost.line, "Sam won")
        let draw = duel(status: "finished").side(viewer: me, otherName: "Ana", now: now)
        XCTAssertEqual(draw.outcome, .draw)
        XCTAssertEqual(draw.line, "A draw")
    }

    func testDuelRowDecodesNumbersOrText() throws {
        let json = """
        [{"id":"\(UUID().uuidString)","challenger_id":"\(me.uuidString)","opponent_id":"\(them.uuidString)","metric":"finish",
          "book_id":null,"length_days":null,"status":"active","created_at":"2026-12-01T00:00:00+00:00","starts_at":null,
          "ends_at":null,"finished_at":null,"challenger_score":"62.5","opponent_score":40,"winner_id":null}]
        """
        let rows = try JSONDecoder().decode([DuelRow].self, from: Data(json.utf8))
        XCTAssertEqual(rows.first?.challengerScore, 62.5)
        XCTAssertEqual(rows.first?.opponentScore, 40)
        XCTAssertEqual(rows.first?.metric, .finish)
        XCTAssertNil(rows.first?.lengthDays)
    }

    // MARK: Club quests

    private let pages = QuestRow(kind: "pages", month: "2026-12-01", target: 900, progress: 640, participants: 3)
    private let half = QuestRow(kind: "halfway", bookTitle: "Dune", target: 50, progress: 3, participants: 4)

    func testQuestNamesAndProgress() {
        XCTAssertEqual(pages.title, "Read 900 pages together in December")
        XCTAssertEqual(pages.progressText, "640 of 900 pages")
        XCTAssertEqual(pages.fraction, 0.711, accuracy: 0.001)
        XCTAssertEqual(half.title, "Everyone past halfway in Dune by the meeting")
        XCTAssertEqual(half.progressText, "3 of 4 readers past halfway")
        XCTAssertEqual(half.fraction, 0.75)
        XCTAssertEqual(QuestRow(kind: "halfway", bookTitle: "Dune", target: 50, progress: 0, participants: 0).progressText, "Nobody has started it yet")
    }

    func testQuestNeverShowsMoreThanTheTarget() {
        let over = QuestRow(kind: "pages", month: "2026-12-01", target: 900, progress: 1200, participants: 3)
        XCTAssertEqual(over.progressText, "900 of 900 pages")
        XCTAssertEqual(over.fraction, 1)
    }

    func testSealLabels() {
        XCTAssertEqual(pages.sealLabel, "December 2026: 900 pages together")
        XCTAssertEqual(half.sealLabel, "Halfway together: Dune")
    }

    // MARK: Notifications

    private func notification(kind: String, data: String, clubId: UUID? = nil) throws -> AppNotification {
        let club = clubId.map { "\"\($0.uuidString)\"" } ?? "null"
        let json = """
        {"id":"\(UUID().uuidString)","kind":"\(kind)","club_id":\(club),"data":\(data),
         "created_at":"2026-12-13T00:00:00Z","updated_at":"2026-12-13T00:00:00Z","read_at":null}
        """
        return try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
    }

    func testDuelNotifications() throws {
        let challenge = try notification(kind: "duel_challenge", data: #"{"actor_name":"Sam","metric":"days","length_days":14}"#)
        XCTAssertEqual(challenge.text().title, "Sam challenged you to a duel")
        XCTAssertEqual(challenge.text().body, "Most days read in two weeks. Accept or decline in Social.")
        XCTAssertEqual(challenge.destination, .league)
        let accepted = try notification(kind: "duel_accepted", data: #"{"actor_name":"Sam","metric":"finish","book_title":"Dune"}"#)
        XCTAssertEqual(accepted.text().body, "First to finish Dune. It starts now.")
        let lost = try notification(kind: "duel_result", data: #"{"actor_name":"Sam","result":"lost"}"#)
        XCTAssertEqual(lost.text().title, "Your duel with Sam is over")
        XCTAssertEqual(lost.text().body, "Sam took this one. Rematch?")
        let won = try notification(kind: "duel_result", data: #"{"actor_name":"Sam","result":"won"}"#)
        XCTAssertEqual(won.text().title, "You won your duel with Sam")
        XCTAssertNil(won.text().body)
    }

    func testQuestNotificationOpensTheClub() throws {
        let club = UUID()
        let n = try notification(
            kind: "club_quest",
            data: #"{"club_name":"Night Owls","quest_kind":"pages","target":900,"month":"2026-12-01"}"#,
            clubId: club
        )
        XCTAssertEqual(n.text().title, "Night Owls completed a quest")
        XCTAssertEqual(n.text().body, "Read 900 pages together in December")
        XCTAssertEqual(n.destination, .club(.club(club)))
    }

    func testLeaguePathOpensTheLeague() {
        XCTAssertEqual(AppNotification.destination(forPath: "/friends/league"), .league)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends/league?week=last"), .league)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends"), .friends)
    }
}
