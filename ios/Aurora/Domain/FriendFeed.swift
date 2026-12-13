import Foundation

/// "What friends are reading" shows one row per friend, per book, per day, not one per log.
/// The reader syncs every page turn and people nudge their place back, so the raw log read
/// "66%, 75%, 76%, 75%, 74%..." for one evening. Mirrors src/domain/friend-feed.ts.
enum FriendFeed {
    struct Event {
        let percent: Double
        let createdAt: String
        let userId: UUID?
        let bookId: UUID?
    }

    /// Indexes (into the newest-first `events`) of each kept row, with the points gained since
    /// the last log before that day, when that log was loaded. A day that only moved someone
    /// back (or nowhere) is dropped, unless that is when they finished.
    static func collapse(_ events: [Event], limit: Int = 20) -> [(index: Int, gain: Double?)] {
        var out: [(index: Int, gain: Double?)] = []
        var seen = Set<String>()
        // ISO timestamps from Postgres: the date is the first 10 characters (UTC), like the website.
        func day(_ e: Event) -> Substring { e.createdAt.prefix(10) }
        for (i, e) in events.enumerated() {
            if out.count >= limit { break }
            guard let user = e.userId, let book = e.bookId else { continue }
            let key = "\(user):\(book):\(day(e))"
            guard seen.insert(key).inserted else { continue }
            let before = events[(i + 1)...].first { $0.userId == user && $0.bookId == book && day($0) != day(e) }
            let gain = before.map { e.percent - $0.percent }
            let finishedNow = e.percent >= 100 && (before.map { $0.percent < 100 } ?? true)
            if let gain, gain < 1, !finishedNow { continue }
            out.append((i, gain))
        }
        return out
    }

    /// "+10%" beside a row, only when it adds something.
    static func gainLabel(_ gain: Double?, percent: Double) -> String? {
        guard let gain, percent < 100 else { return nil }
        let points = Int(gain.rounded(.down))
        return points >= 1 ? "+\(points)%" : nil
    }
}
