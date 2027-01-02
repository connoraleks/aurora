import Foundation

/// "What friends are reading" shows one row per friend, per book, per day, not one per log.
/// The reader syncs every page turn and people nudge their place back, so the raw log read
/// "66%, 75%, 76%, 75%, 74%..." for one evening. A day ends at midnight where the person looking
/// is, so an evening's reading is one row for them. Mirrors src/domain/friend-feed.ts.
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
    static func collapse(_ events: [Event], zone: TimeZone = .current, limit: Int = 20) -> [(index: Int, gain: Double?)] {
        var out: [(index: Int, gain: Double?)] = []
        var seen = Set<String>()
        let days = events.map { day($0.createdAt, in: zone) }
        for (i, e) in events.enumerated() {
            if out.count >= limit { break }
            guard let user = e.userId, let book = e.bookId else { continue }
            let key = "\(user):\(book):\(days[i])"
            guard seen.insert(key).inserted else { continue }
            let before = (i + 1 ..< events.count).first { events[$0].userId == user && events[$0].bookId == book && days[$0] != days[i] }.map { events[$0] }
            let gain = before.map { e.percent - $0.percent }
            let finishedNow = e.percent >= 100 && (before.map { $0.percent < 100 } ?? true)
            if let gain, gain < 1, !finishedNow { continue }
            out.append((i, gain))
        }
        return out
    }

    /// The calendar day of a Postgres timestamp, in the zone of whoever is looking.
    private static func day(_ at: String, in zone: TimeZone) -> String {
        Timestamp.date(at).map { DateFormatting.text($0, "yyyy-MM-dd", zone: zone) } ?? String(at.prefix(10))
    }

    /// "+10%" beside a row, only when it adds something.
    static func gainLabel(_ gain: Double?, percent: Double) -> String? {
        guard let gain, percent < 100 else { return nil }
        let points = Int(gain.rounded(.down))
        return points >= 1 ? "+\(points)%" : nil
    }

    /// A quote a friend saved, as the feed reads it: when, who and from which book. Never the passage.
    struct QuoteSave {
        let createdAt: String
        let userId: UUID?
        let bookId: UUID?
    }

    /// Collapses newest-first quote saves to one row per friend, book and day: the index of
    /// the day's newest save, and how many quotes it stands for. "Sam saved 3 quotes from
    /// Dune", not three rows. Same as collapseQuoteSaves on the website.
    static func collapseQuotes(_ saves: [QuoteSave], zone: TimeZone = .current, limit: Int = 20) -> [(index: Int, count: Int)] {
        var out: [(index: Int, count: Int)] = []
        var rows: [String: Int] = [:]
        for (i, save) in saves.enumerated() {
            guard let user = save.userId, let book = save.bookId else { continue }
            let key = "\(user):\(book):\(day(save.createdAt, in: zone))"
            if let row = rows[key] {
                out[row].count += 1
            } else if out.count < limit {
                rows[key] = out.count
                out.append((i, 1))
            }
        }
        return out
    }

    /// "saved a quote from" or "saved 3 quotes from", between the friend's name and the book's title.
    static func quoteVerb(_ count: Int) -> String {
        count == 1 ? "saved a quote from" : "saved \(count) quotes from"
    }

    /// Finishing a book shows in Activity once, as the card friends can cheer and answer
    /// (ReviewCard), so the progress row for the same finish steps aside: the indexes of the
    /// events to keep. A finish with no card (the copy went back to Reading, say) keeps its row.
    /// Same as withoutCardFinishes on the website.
    static func withoutCardFinishes(_ events: [Event], cards: [(userId: UUID, bookId: UUID)]) -> [Int] {
        let carded = Set(cards.map { "\($0.userId):\($0.bookId)" })
        return events.indices.filter { i in
            let e = events[i]
            guard e.percent >= 100, let user = e.userId, let book = e.bookId else { return true }
            return !carded.contains("\(user):\(book)")
        }
    }
}
