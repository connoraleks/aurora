import Foundation

/// The words on the club page's hub, the same as the website's src/domain/club-hub.ts: one
/// line under the current book saying where you stand, and a short status on each row of the
/// list under "This week". ClubHubTests repeats the website's test cases.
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

    /// The vote row: what the open round is doing, and the word on its badge (none when closed).
    static func vote(title: String?, status: String?) -> (line: String, badge: String?) {
        guard let title, let status else { return ("No round open", nil) }
        if status == "voting" { return ("\(title): voting open", "Vote") }
        return ("\(title): nominations open", "Nominate")
    }

    static func polls(open: Int) -> String {
        open <= 0 ? "Ask the club a question" : "\(open) open \(open == 1 ? "poll" : "polls")"
    }

    /// The Chat row: the last thing said, or an invitation to start.
    static func chat(last: String?) -> String { last ?? "Say hello to the club" }

    /// The Club shelf row: how many free books stand there, and who added the last one ("You",
    /// a name, or nil when they've left).
    static func shelf(count: Int, latest: (title: String, by: String?)?) -> String {
        guard count > 0 else { return "Free books everyone can open" }
        let free = "\(count) free \(count == 1 ? "book" : "books")"
        guard let latest else { return free }
        return "\(free) · " + (latest.by.map { "\($0) added \(latest.title)" } ?? "Latest: \(latest.title)")
    }

    /// The Reports row, there for admins while a report is open.
    static func reports(open: Int) -> String {
        "\(open) \(open == 1 ? "report" : "reports") to look at"
    }

    static func wishlists(overlaps: Int, top: String?, lists: Int) -> String {
        if overlaps > 0 {
            return "\(overlaps) \(overlaps == 1 ? "book" : "books") on 2+ lists" + (top.map { ", top: \($0)" } ?? "")
        }
        if lists <= 0 { return "Bring your wishlist to find shared picks" }
        return "\(lists) \(lists == 1 ? "list" : "lists") brought"
    }

    /// `shown` is how many upcoming meetings were loaded; the club page loads three at most.
    static func meetings(shown: Int, limit: Int = 3) -> String {
        if shown <= 0 { return "Nothing scheduled" }
        if shown >= limit { return "\(limit) or more coming up" }
        return "\(shown) coming up"
    }

    /// The Books row: the next pick and how many the club has finished (counted up to `limit`).
    static func books(upNext: String?, finished: Int, limit: Int = 20) -> String {
        var parts: [String] = []
        if let upNext { parts.append("Up next: \(upNext)") }
        if finished > 0 { parts.append("\(finished >= limit ? "\(limit)+" : String(finished)) finished") }
        return parts.isEmpty ? "Up next and past books" : parts.joined(separator: " · ")
    }

    struct Week {
        let userId: UUID
        let days: Int
    }

    /// The People row: members, and who read the most days this week (rows already ranked).
    static func people(members: Int, ranked: [Week], me: UUID?, nameOf: (UUID) -> String) -> String {
        let count = "\(members) \(members == 1 ? "member" : "members")"
        guard let top = ranked.first, top.days > 0, members >= 2 else { return count }
        // A tie for the most days names nobody.
        if ranked.count > 1, ranked[1].days == top.days { return count }
        return "\(count) · \(top.userId == me ? "You lead" : "\(nameOf(top.userId)) leads") this week"
    }
}
