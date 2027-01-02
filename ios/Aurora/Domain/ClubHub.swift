import Foundation

/// The words on the club's page, the same as the website's src/domain/club-hub.ts: one line under
/// the current book saying where you stand, and a status short enough for a tile on each way into
/// the club (Chat, Vote, Library, Meetings, Wishlists, Polls). The room itself is in
/// ClubRoom.swift. ClubHubTests repeats the website's test cases.
enum ClubHub {
    struct Standing {
        let userId: UUID
        let percent: Double
    }

    private static func pct(_ p: Double) -> Int { Percent.whole(p) }

    /// "You're at 42% · Ana leads at 71%". Percents round down, as everywhere.
    static func standing(_ rows: [Standing], me: UUID?, nameOf: (UUID) -> String) -> String {
        guard !rows.isEmpty else { return "Nobody has logged progress yet" }
        let sorted = rows.sorted { $0.percent > $1.percent }
        let leader = sorted[0]
        let leaderPct = pct(leader.percent)
        let leaderPart = leaderPct >= 100 ? "\(nameOf(leader.userId)) has finished" : "\(nameOf(leader.userId)) leads at \(leaderPct)%"
        guard let me, let mine = rows.first(where: { $0.userId == me }) else { return leaderPart }
        let minePct = pct(mine.percent)
        let minePart = minePct >= 100 ? "You've finished" : "You're at \(minePct)%"
        if mine.userId == leader.userId || minePct >= leaderPct {
            return rows.count > 1 && minePct < 100 ? "You're in the lead at \(minePct)%" : minePart
        }
        return "\(minePart) · \(leaderPart)"
    }

    /// A club's open round, with the reader's part in it.
    struct Round: Decodable {
        struct Ballot: Decodable {}
        struct Nomination: Decodable {
            /// From the wishlists, so not a book the reader put forward.
            let fromOverlap: Bool?
            enum CodingKeys: String, CodingKey { case fromOverlap = "from_overlap" }
        }

        let status: String
        /// Their ballots in it: one, or none yet.
        var ballots: [Ballot] = []
        var nominations: [Nomination] = []
    }

    /// The Vote tile. `yourTurn`: you haven't voted, or put a book forward, yet, so the tile has a badge.
    static func vote(_ round: Round?) -> (line: String, yourTurn: Bool) {
        guard let round else { return ("None open", false) }
        if round.status == "voting" { return ("Voting is open", round.ballots.isEmpty) }
        return ("Nominations open", round.nominations.allSatisfy { $0.fromOverlap == true })
    }

    static func polls(open: Int) -> String { open > 0 ? "\(open) open" : "None open" }

    /// The Chat tile, first of them: the last thing said, or an invitation to start.
    static func chat(last: String?) -> String { last ?? "Say hello" }

    /// The Library tile: how many free books everyone can open.
    static func library(count: Int) -> String { count > 0 ? Words.counted(count, "free book") : "Free books" }

    /// The Reports row, there for admins while a report is open.
    static func reports(open: Int) -> String {
        "\(open) \(open == 1 ? "report" : "reports") to look at"
    }

    static func wishlists(overlaps: Int, lists: Int) -> String {
        if overlaps > 0 { return "\(overlaps) in common" }
        // Nothing in common yet, but the page still shows what everyone wants to read.
        return lists > 0 ? Words.counted(lists, "list") : "Bring yours"
    }

    /// "Reading since December 19 · 8 days", under the book a club is reading: the day it started,
    /// where the viewer is, and how long ago that was in the roundest unit that still says something.
    static func readingSince(_ startedAt: String?, now: Date = .now, zone: TimeZone = .current) -> String? {
        guard let startedAt, let start = Timestamp.date(startedAt) else { return nil }
        let day = DateFormatting.text(start, "yyyy-MM-dd", zone: zone)
        let today = DateFormatting.text(now, "yyyy-MM-dd", zone: zone)
        guard let days = BuddySchedule.daysBetween(day, today) else { return nil }
        if days <= 0 { return "Started today" }
        let long = days < 14 ? Words.counted(days, "day")
            : days < 61 ? Words.counted(days / 7, "week")
            : days < 365 ? Words.counted(Int(Double(days) / 30.4375), "month")
            : Words.counted(max(1, Int(Double(days) / 365.25)), "year")
        return "Reading since \(FinishPlan.date(day, today: today)) · \(long)"
    }

    private static func daysOff(_ left: Int) -> String {
        left == 0 ? "today" : left > 0 ? "\(Words.counted(left, "day")) left" : "\(Words.counted(-left, "day")) ago"
    }

    /// The "Finish by" line under the current book: the day the club aims to be done, and how far
    /// off it is. A club that never meets can run on this and its comments alone.
    static func finishBy(_ day: String?, today: String) -> String {
        guard let day else { return "No date set" }
        guard let left = BuddySchedule.daysBetween(today, day) else { return day }
        return "\(FinishPlan.date(day, today: today)) · \(daysOff(left))"
    }

    /// The same beside the book's name in the club's room: "by Jan 1 · 5 days left". Nil with no date.
    static func finishByShort(_ day: String?, today: String) -> String? {
        guard let day, let left = BuddySchedule.daysBetween(today, day) else { return nil }
        return "by \(DateFormatting.monthDay(day) ?? day) · \(daysOff(left))"
    }

    /// Where the date picker starts for a club that has no date yet, or one that has passed.
    static let finishDays = 28

    /// The Meetings tile: the next one's day where the meeting is ("Jan 4"), or none.
    static func meetings(next: (startsAt: String, timezone: String)?) -> String {
        guard let next, let start = Timestamp.date(next.startsAt) else { return "None yet" }
        return DateFormatting.text(start, "MMM d", zone: TimeZone(identifier: next.timezone) ?? .current)
    }

    /// The line to the club's Books page: the next pick and how many the club has finished (counted up to `limit`).
    static func books(upNext: String?, finished: Int, limit: Int = 200) -> String {
        var parts: [String] = []
        if let upNext { parts.append("Up next: \(upNext)") }
        if finished > 0 { parts.append("\(finished >= limit ? "\(limit)+" : String(finished)) finished") }
        return parts.isEmpty ? "Up next and past books" : parts.joined(separator: " · ")
    }
}
