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

    /// A quote a friend saved, as the feed reads it: when, who and from which book. Never the passage.
    struct QuoteSave {
        let createdAt: String
        let userId: UUID?
        let bookId: UUID?
    }

    /// Collapses newest-first quote saves to one row per friend, book and day: the index of
    /// the day's newest save, and how many quotes it stands for. "Sam saved 3 quotes from
    /// Dune", not three rows. Same as collapseQuoteSaves on the website.
    static func collapseQuotes(_ saves: [QuoteSave], limit: Int = 20) -> [(index: Int, count: Int)] {
        var out: [(index: Int, count: Int)] = []
        var rows: [String: Int] = [:]
        for (i, save) in saves.enumerated() {
            guard let user = save.userId, let book = save.bookId else { continue }
            let key = "\(user):\(book):\(save.createdAt.prefix(10))"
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
