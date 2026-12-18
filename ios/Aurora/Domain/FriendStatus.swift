import Foundation

/// What a friend is up to, for the Friends bar and the friends list: reading right now, or
/// the last progress they logged. Same rules as src/domain/friend-status.ts.
struct FriendStatus: Equatable {
    struct Reading: Equatable {
        let book: BookSummary
        let startedAt: String
        /// Set when it came from a progress log (widget, Audible screenshot, log sheet).
        var loggedAt: String? = nil
    }

    struct Latest: Equatable {
        let book: BookSummary
        let percent: Double
        let at: String
    }

    /// A book open in the app right now, or one logged in the last few minutes.
    var reading: Reading?
    /// Their newest progress, when you can see any.
    var latest: Latest?
    /// When they last had the app or website open (or cheered, commented...), when you may see it.
    var activeAt: String?

    /// The book to show beside their name.
    var book: BookSummary? { reading?.book ?? latest?.book }

    /// One status per friend from who is reading now and the recent activity (any order).
    /// Friends with neither are left out; `FriendStatus()` answers for them.
    static func statuses(
        reading: [(user: UUID, book: BookSummary, startedAt: String, loggedAt: String?)],
        activity: [(user: UUID, book: BookSummary, percent: Double, at: String)],
        active: [(user: UUID, at: String)] = []
    ) -> [UUID: FriendStatus] {
        var map: [UUID: FriendStatus] = [:]
        for row in reading {
            // ISO 8601 timestamps from Postgres sort as text.
            if let current = map[row.user]?.reading, current.startedAt >= row.startedAt { continue }
            map[row.user, default: FriendStatus()].reading = Reading(book: row.book, startedAt: row.startedAt, loggedAt: row.loggedAt)
        }
        for row in activity {
            if let current = map[row.user]?.latest, current.at >= row.at { continue }
            map[row.user, default: FriendStatus()].latest = Latest(book: row.book, percent: row.percent, at: row.at)
        }
        for row in active {
            if let current = map[row.user]?.activeAt, current >= row.at { continue }
            map[row.user, default: FriendStatus()].activeAt = row.at
        }
        return map
    }

    static func statuses(reading: [ReadingNow], activity: [FriendActivity], lastActive: [UUID: String] = [:]) -> [UUID: FriendStatus] {
        statuses(
            reading: reading.map { (user: $0.user.id, book: $0.book, startedAt: $0.startedAt, loggedAt: $0.loggedAt) },
            activity: activity.compactMap { row in
                guard let user = row.user, let book = row.book else { return nil }
                return (user: user.id, book: book, percent: row.percent, at: row.createdAt)
            },
            active: lastActive.map { (user: $0.key, at: $0.value) }
        )
    }

    /// How long ago, short enough for a chip: "now", "12m", "2h", "3d", "5w", "1y".
    static func shortAgo(_ at: String, now: Date = Date()) -> String {
        guard let date = Timestamp.date(at) else { return "" }
        let minutes = max(0, Int((now.timeIntervalSince(date) / 60).rounded(.down)))
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        if days < 7 { return "\(days)d" }
        if days < 365 { return "\(days / 7)w" }
        return "\(days / 365)y"
    }

    /// "18 min", "1 h 5 min", "just started": how long a book has been open.
    static func readingTime(_ startedAt: String, now: Date = Date()) -> String {
        guard let date = Timestamp.date(startedAt) else { return "" }
        let minutes = max(0, Int((now.timeIntervalSince(date) / 60).rounded()))
        if minutes < 1 { return "just started" }
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    /// How a "reading now" shows beside a name: "18 min" in the reader, "4m ago" from a log.
    static func readingCaption(_ reading: Reading, now: Date = Date()) -> String {
        if let loggedAt = reading.loggedAt {
            let text = ReadingNow.loggedAgo(loggedAt, now: now)
            return text.hasPrefix("logged ") ? String(text.dropFirst("logged ".count)) : text
        }
        return readingTime(reading.startedAt, now: now)
    }

    /// When they were last around: the newer of their last progress and their last time in the app.
    var lastSeenAt: String? {
        guard let a = latest?.at else { return activeAt }
        guard let b = activeAt else { return a }
        guard let da = Timestamp.date(a), let db = Timestamp.date(b) else { return a }
        return db > da ? b : a
    }

    /// Under a friend's photo in the Friends bar: "18 min" while reading, else "2h ago" (last seen).
    func chipCaption(now: Date = Date()) -> String? {
        if let reading { return Self.readingCaption(reading, now: now) }
        guard let at = lastSeenAt else { return nil }
        let ago = Self.shortAgo(at, now: now)
        if ago.isEmpty { return nil }
        return ago == "now" ? "just now" : "\(ago) ago"
    }

    /// A friend's row in the list: "The Salt Road · 18 min" while reading, else
    /// "62% through The Salt Road · 2h" or "Finished The Salt Road · 1d", or "Active 3h ago"
    /// with no progress to show. Nil when there is
    /// nothing to say (the row shows their @username instead). Percents round down.
    func line(now: Date = Date()) -> String? {
        if let reading { return "\(reading.book.title) · \(Self.readingCaption(reading, now: now))" }
        guard let latest else {
            guard let activeAt else { return nil }
            let ago = Self.shortAgo(activeAt, now: now)
            if ago.isEmpty { return nil }
            return ago == "now" ? "Active just now" : "Active \(ago) ago"
        }
        let ago = Self.shortAgo(latest.at, now: now)
        return latest.percent >= 100
            ? "Finished \(latest.book.title) · \(ago)"
            : "\(Int(latest.percent.rounded(.down)))% through \(latest.book.title) · \(ago)"
    }

    private var rank: Int { reading != nil ? 0 : lastSeenAt != nil ? 1 : 2 }

    /// Friends in the order the bar and the list show them: reading now first (whoever opened
    /// a book last leads), then whoever was around last (progress or time in the app), then
    /// everyone else by name.
    static func order(_ friends: [FriendLink], by statuses: [UUID: FriendStatus]) -> [FriendLink] {
        friends.sorted { a, b in
            let sa = statuses[a.id] ?? FriendStatus(), sb = statuses[b.id] ?? FriendStatus()
            if sa.rank != sb.rank { return sa.rank < sb.rank }
            if let ra = sa.reading, let rb = sb.reading, ra.startedAt != rb.startedAt { return ra.startedAt > rb.startedAt }
            if sa.reading == nil, let la = sa.lastSeenAt.flatMap(Timestamp.date), let lb = sb.lastSeenAt.flatMap(Timestamp.date), la != lb { return la > lb }
            return a.person.displayName.localizedCompare(b.person.displayName) == .orderedAscending
        }
    }

    /// Friends whose name or @username matches what was typed (two letters or more).
    static func match(_ friends: [FriendLink], query: String) -> [FriendLink] {
        var q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.hasPrefix("@") { q.removeFirst() }
        guard q.count >= 2 else { return [] }
        let handle = q.replacingOccurrences(of: " ", with: "_")
        return friends.filter { $0.person.displayName.lowercased().contains(q) || $0.person.username.lowercased().hasPrefix(handle) }
    }
}
