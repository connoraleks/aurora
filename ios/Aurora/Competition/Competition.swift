import Foundation
import Supabase

// Competition: the weekly friend league, duels and club quests. Scoring lives in the database
// (supabase/migrations/20270105000100_competition.sql), so the website and the app agree.
// This file only says how things read, mirroring src/domain/competition.ts.

/// One row of public.friend_league().
struct LeagueRow: Decodable, Identifiable, Hashable {
    let weekStart: String
    let userId: UUID
    let pages: Int
    let finishes: Int
    let days: Int
    let points: Int
    let rank: Int
    let daysRank: Int

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case weekStart = "week_start"
        case userId = "user_id"
        case pages, finishes, days, points, rank
        case daysRank = "days_rank"
    }

    /// "340 pages · 1 finish · 5 days".
    var detail: String {
        var parts = [Competition.plural(pages, "page")]
        if finishes > 0 { parts.append(Competition.plural(finishes, "finish", "finishes")) }
        parts.append(Competition.plural(days, "day"))
        return parts.joined(separator: " · ")
    }
}

/// A league row with the person it belongs to.
struct LeagueEntry: Identifiable, Hashable {
    let row: LeagueRow
    let person: Person
    var id: UUID { row.userId }
}

/// Your league board for one week. Empty until you join.
struct League: Hashable {
    var joined = false
    var weekStart: String?
    var rows: [LeagueEntry] = []

    /// The same people ordered by days read.
    var byDays: [LeagueEntry] {
        rows.sorted {
            if $0.row.daysRank != $1.row.daysRank { return $0.row.daysRank < $1.row.daysRank }
            return $0.row.pages > $1.row.pages
        }
    }

    /// The top three of a finished week, or nothing when nobody read or you were on your own.
    var podium: [LeagueEntry] {
        guard rows.count >= 2, rows.contains(where: { $0.row.points > 0 }) else { return [] }
        return Array(rows.filter { $0.row.rank <= 3 && $0.row.points > 0 }.prefix(3))
    }
}

enum DuelMetric: String, Decodable, CaseIterable, Identifiable {
    case pages, days, finish

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pages: "Most pages"
        case .days: "Most days read"
        case .finish: "First to finish a book"
        }
    }

    var hint: String {
        switch self {
        case .pages: "Whoever reads the most pages, in any format."
        case .days: "Whoever reads on the most days. Good for steady readers."
        case .finish: "Pick a book you both want to read. First to finish it wins."
        }
    }
}

/// One row of public.my_duels().
struct DuelRow: Decodable, Identifiable, Hashable {
    let id: UUID
    let challengerId: UUID
    let opponentId: UUID
    let metric: DuelMetric
    let bookId: UUID?
    let lengthDays: Int?
    /// "pending", "active" or "finished".
    let status: String
    let createdAt: String
    let startsAt: String?
    let endsAt: String?
    let finishedAt: String?
    /// Nil before it starts, and for the other side of a race on a book they keep private.
    let challengerScore: Double?
    let opponentScore: Double?
    let winnerId: UUID?

    enum CodingKeys: String, CodingKey {
        case id, metric, status
        case challengerId = "challenger_id"
        case opponentId = "opponent_id"
        case bookId = "book_id"
        case lengthDays = "length_days"
        case createdAt = "created_at"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case finishedAt = "finished_at"
        case challengerScore = "challenger_score"
        case opponentScore = "opponent_score"
        case winnerId = "winner_id"
    }

    init(
        id: UUID, challengerId: UUID, opponentId: UUID, metric: DuelMetric, bookId: UUID? = nil, lengthDays: Int? = 7,
        status: String, createdAt: String = "", startsAt: String? = nil, endsAt: String? = nil, finishedAt: String? = nil,
        challengerScore: Double? = 0, opponentScore: Double? = 0, winnerId: UUID? = nil
    ) {
        self.id = id
        self.challengerId = challengerId
        self.opponentId = opponentId
        self.metric = metric
        self.bookId = bookId
        self.lengthDays = lengthDays
        self.status = status
        self.createdAt = createdAt
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.finishedAt = finishedAt
        self.challengerScore = challengerScore
        self.opponentScore = opponentScore
        self.winnerId = winnerId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        challengerId = try c.decode(UUID.self, forKey: .challengerId)
        opponentId = try c.decode(UUID.self, forKey: .opponentId)
        metric = (try? c.decode(DuelMetric.self, forKey: .metric)) ?? .pages
        bookId = try? c.decodeIfPresent(UUID.self, forKey: .bookId)
        lengthDays = try? c.decodeIfPresent(Int.self, forKey: .lengthDays)
        status = try c.decode(String.self, forKey: .status)
        createdAt = (try? c.decode(String.self, forKey: .createdAt)) ?? ""
        startsAt = try? c.decodeIfPresent(String.self, forKey: .startsAt)
        endsAt = try? c.decodeIfPresent(String.self, forKey: .endsAt)
        finishedAt = try? c.decodeIfPresent(String.self, forKey: .finishedAt)
        challengerScore = Competition.numberIfPresent(c, .challengerScore)
        opponentScore = Competition.numberIfPresent(c, .opponentScore)
        winnerId = try? c.decodeIfPresent(UUID.self, forKey: .winnerId)
    }

    /// "Most pages in a week", "Most days read in two weeks", "First to finish Dune".
    func title(bookTitle: String? = nil) -> String {
        Competition.duelTitle(metric: metric, lengthDays: lengthDays, bookTitle: bookTitle)
    }

    /// What a duel looks like from one person's side.
    struct Side: Equatable {
        enum Outcome { case won, lost, draw }
        let otherId: UUID
        let iChallenged: Bool
        let mine: Double
        /// Nil when they keep the book private: how far they are is theirs to know.
        let theirs: Double?
        /// Where it stands, or how it ended.
        let line: String
        let outcome: Outcome?
    }

    /// `otherName` is the other person's first name.
    func side(viewer: UUID, otherName: String, now: Date = Date()) -> Side {
        let iChallenged = challengerId == viewer
        let mine = (iChallenged ? challengerScore : opponentScore) ?? 0
        let theirScore = iChallenged ? opponentScore : challengerScore
        let theirs = theirScore == nil && metric == .finish && status != "pending" ? nil : theirScore ?? 0
        let otherId = iChallenged ? opponentId : challengerId
        func make(_ line: String, _ outcome: Side.Outcome? = nil) -> Side {
            Side(otherId: otherId, iChallenged: iChallenged, mine: mine, theirs: theirs, line: line, outcome: outcome)
        }
        if status == "pending" {
            return make(iChallenged ? "Waiting for \(otherName) to answer" : "\(otherName) challenged you")
        }
        if status == "finished" {
            guard let winnerId else { return make("A draw", .draw) }
            return winnerId == viewer ? make("You won", .won) : make("\(otherName) won", .lost)
        }
        guard let theirs else { return make("\(otherName) keeps this book private") }
        let standing = mine == theirs ? "Level" : mine > theirs ? "You're ahead" : "\(otherName) is ahead"
        if metric != .finish, let endsAt, let end = Timestamp.date(endsAt) {
            return make("\(standing) · \(Competition.timeLeft(until: end, now: now))")
        }
        return make(standing)
    }
}

/// A duel with the two people and, for a race, the book.
struct Duel: Identifiable, Hashable {
    struct Book: Decodable, Hashable {
        let id: UUID
        let title: String
        let authors: [String]
        let coverUrl: String?

        enum CodingKeys: String, CodingKey {
            case id, title, authors
            case coverUrl = "cover_url"
        }
    }

    let row: DuelRow
    let challenger: Person
    let opponent: Person
    let book: Book?

    var id: UUID { row.id }

    func other(for viewer: UUID?) -> Person { row.challengerId == viewer ? opponent : challenger }
}

/// One row of public.club_quests().
struct QuestRow: Decodable, Identifiable, Hashable {
    let id: UUID
    /// "pages" (a month of reading together) or "halfway" (everyone past halfway by the meeting).
    let kind: String
    let month: String?
    let clubBookId: UUID?
    let bookTitle: String?
    let target: Int
    let progress: Int
    let participants: Int
    let startsAt: String
    let endsAt: String
    let completedAt: String?
    let myPages: Int?
    let helped: Bool

    enum CodingKeys: String, CodingKey {
        case id, kind, month, target, progress, participants, helped
        case clubBookId = "club_book_id"
        case bookTitle = "book_title"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case completedAt = "completed_at"
        case myPages = "my_pages"
    }

    init(
        id: UUID = UUID(), kind: String, month: String? = nil, clubBookId: UUID? = nil, bookTitle: String? = nil,
        target: Int, progress: Int, participants: Int, startsAt: String = "", endsAt: String = "",
        completedAt: String? = nil, myPages: Int? = nil, helped: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.month = month
        self.clubBookId = clubBookId
        self.bookTitle = bookTitle
        self.target = target
        self.progress = progress
        self.participants = participants
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.completedAt = completedAt
        self.myPages = myPages
        self.helped = helped
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(String.self, forKey: .kind)
        month = try? c.decodeIfPresent(String.self, forKey: .month)
        clubBookId = try? c.decodeIfPresent(UUID.self, forKey: .clubBookId)
        bookTitle = try? c.decodeIfPresent(String.self, forKey: .bookTitle)
        target = Int(Competition.number(c, .target))
        progress = Int(Competition.number(c, .progress))
        participants = Int(Competition.number(c, .participants))
        startsAt = (try? c.decode(String.self, forKey: .startsAt)) ?? ""
        endsAt = (try? c.decode(String.self, forKey: .endsAt)) ?? ""
        completedAt = try? c.decodeIfPresent(String.self, forKey: .completedAt)
        myPages = try? c.decodeIfPresent(Int.self, forKey: .myPages)
        helped = (try? c.decode(Bool.self, forKey: .helped)) ?? false
    }

    var completed: Bool { completedAt != nil }
    var isPages: Bool { kind == "pages" }

    /// "Read 900 pages together in December", "Everyone past halfway in Dune by the meeting".
    var title: String { Competition.questTitle(kind: kind, month: month, target: target, bookTitle: bookTitle) }

    /// "640 of 900 pages", "3 of 4 readers past halfway".
    var progressText: String {
        if isPages { return "\(Competition.n(min(progress, target))) of \(Competition.n(target)) pages" }
        if participants == 0 { return "Nobody has started it yet" }
        return "\(Competition.n(progress)) of \(Competition.plural(participants, "reader")) past halfway"
    }

    var fraction: Double {
        let total = isPages ? target : participants
        return total > 0 ? max(0, min(1, Double(progress) / Double(total))) : 0
    }

    /// What a completed quest is remembered as: "December 2026: 900 pages together".
    var sealLabel: String {
        if isPages {
            let when = month.flatMap { Competition.monthName($0, withYear: true) }.map { "\($0): " } ?? ""
            return "\(when)\(Competition.n(target)) pages together"
        }
        return "Halfway together: \(bookTitle ?? "a club read")"
    }

    /// SF Symbol in the middle of a club seal.
    var sealSymbol: String { isPages ? "book.pages.fill" : "circle.lefthalf.filled" }
}

enum Competition {
    static let leagueRules =
        "Pages read in any format, up to 400 from one book in a day, plus 50 for each book you finish. Imported history doesn't count. A new week starts every Monday."

    static let duelLengths = [7, 14]

    static func n(_ value: Int) -> String { value.formatted(.number.locale(Locale(identifier: "en_US"))) }

    static func plural(_ count: Int, _ one: String, _ many: String? = nil) -> String {
        "\(n(count)) \(count == 1 ? one : (many ?? one + "s"))"
    }

    /// As `number`, but nil when it's missing or null.
    static func numberIfPresent<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Double? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return nil }
        return number(c, key)
    }

    /// numeric arrives as a number or, from some clients, a string; missing counts as 0.
    static func number<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Double {
        if let d = try? c.decodeIfPresent(Double.self, forKey: key) { return d }
        if let s = try? c.decodeIfPresent(String.self, forKey: key) { return Double(s) ?? 0 }
        return 0
    }

    private static let utc = TimeZone(identifier: "UTC")!

    private static func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }

    private static func formatted(_ date: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = utc
        f.dateFormat = format
        return f.string(from: date)
    }

    /// "Dec 7 – 13" for the week starting on `weekStart` (YYYY-MM-DD).
    static func weekLabel(_ weekStart: String) -> String {
        guard let start = DateFormatting.day.date(from: String(weekStart.prefix(10))) else { return "" }
        let end = start.addingTimeInterval(6 * 86_400)
        let calendar = utcCalendar()
        let sameMonth = calendar.component(.month, from: start) == calendar.component(.month, from: end)
        return "\(formatted(start, "MMM d")) – \(formatted(end, sameMonth ? "d" : "MMM d"))"
    }

    /// "December", or "December 2026", for a YYYY-MM-DD month.
    static func monthName(_ month: String, withYear: Bool = false) -> String? {
        guard let date = DateFormatting.day.date(from: String(month.prefix(10))) else { return nil }
        return formatted(date, withYear ? "MMMM yyyy" : "MMMM")
    }

    /// The slim League row on Friends: your place this week and any duels, in two short
    /// lines. `answer` says a friend is waiting on you. Mirrors leagueRowText on the website.
    static func leagueRowText(joined: Bool, rank: Int?, points: Int, players: Int, duelInvites: Int, duelsRunning: Int)
        -> (title: String, detail: String, answer: Bool) {
        let duels: String? = duelInvites > 0
            ? (duelInvites == 1 ? "A friend challenged you to a duel" : "\(duelInvites) friends challenged you to a duel")
            : duelsRunning > 0 ? "\(duelsRunning) \(duelsRunning == 1 ? "duel" : "duels") running" : nil
        let answer = duelInvites > 0
        let pointsText = "\(n(points)) \(points == 1 ? "point" : "points")"
        guard joined else {
            return ("League and duels", duels ?? "Join the weekly league, scored in pages read", answer)
        }
        if let rank, players > 1 {
            return ("League · \(ordinal(rank)) of \(players) this week", "\(pointsText) · \(duels ?? "Challenge a friend to a duel")", answer)
        }
        return ("League · \(pointsText) this week", duels ?? "No friends in the league yet", answer)
    }

    static func ordinal(_ rank: Int) -> String {
        let tens = rank % 100
        if (11 ... 13).contains(tens) { return "\(rank)th" }
        switch rank % 10 {
        case 1: return "\(rank)st"
        case 2: return "\(rank)nd"
        case 3: return "\(rank)rd"
        default: return "\(rank)th"
        }
    }

    static func duelTitle(metric: DuelMetric, lengthDays: Int?, bookTitle: String? = nil) -> String {
        if metric == .finish { return "First to finish \(bookTitle ?? "the book")" }
        let length = lengthDays == 14 ? "two weeks" : "a week"
        return "\(metric == .pages ? "Most pages" : "Most days read") in \(length)"
    }

    /// "120 pages", "4 days", "62%".
    static func duelScore(_ metric: DuelMetric, _ score: Double?) -> String {
        guard let score else { return "Private" }
        if metric == .finish { return score >= 100 ? "Finished" : "\(Int(score.rounded(.down)))%" }
        return plural(Int(score.rounded()), metric == .pages ? "page" : "day")
    }

    /// "3 days left", "5 hours left", "Ends soon".
    static func timeLeft(until end: Date, now: Date = Date()) -> String {
        let seconds = end.timeIntervalSince(now)
        if seconds <= 3600 { return "Ends soon" }
        let hours = Int(seconds / 3600)
        if hours < 24 { return "\(plural(hours, "hour")) left" }
        return "\(plural(hours / 24, "day")) left"
    }

    static func questTitle(kind: String, month: String?, target: Int, bookTitle: String?) -> String {
        if kind == "pages" {
            let when = month.flatMap { monthName($0) }.map { " in \($0)" } ?? ""
            return "Read \(n(target)) pages together\(when)"
        }
        return "Everyone past halfway in \(bookTitle ?? "the club read") by the meeting"
    }

    /// The database explains refusals in plain words ("you already have a duel going with them").
    static func sentence(_ message: String?, fallback: String) -> String {
        guard let message, !message.isEmpty, message.count <= 120 else { return fallback }
        return message.prefix(1).uppercased() + String(message.dropFirst()) + "."
    }
}

/// Mirrors src/lib/competition.ts and src/app/(app)/friends/league/actions.ts.
extension AuroraAPI {
    private func people(_ ids: [UUID]) async throws -> [UUID: Person] {
        let unique = Array(Set(ids))
        guard !unique.isEmpty else { return [:] }
        let rows: [Person] = try await client
            .from("profiles")
            .select("id, username, display_name, avatar_url")
            .in("id", values: unique.map(\.uuidString))
            .execute()
            .value
        return Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Whether you're in the weekly friend league (user_settings.league_joined_at).
    func leagueJoined() async throws -> Bool {
        struct Row: Decodable { let league_joined_at: String? }
        let me = try await currentUserId()
        let rows: [Row] = try await client
            .from("user_settings")
            .select("league_joined_at")
            .eq("user_id", value: me.uuidString)
            .limit(1)
            .execute()
            .value
        return rows.first?.league_joined_at != nil
    }

    func setLeagueJoined(_ joined: Bool) async throws {
        struct Params: Encodable { let p_joined: Bool }
        try await client.rpc("set_league_joined", params: Params(p_joined: joined)).execute()
    }

    /// Your league board for this week, or `weeksAgo` weeks back.
    func league(weeksAgo: Int = 0) async throws -> League {
        struct Params: Encodable { let p_tz: String; let p_weeks_ago: Int }
        async let joinedTask = leagueJoined()
        let rows: [LeagueRow] = try await client
            .rpc("friend_league", params: Params(p_tz: TimeZone.current.identifier, p_weeks_ago: weeksAgo))
            .execute()
            .value
        let byId = try await people(rows.map(\.userId))
        return League(
            joined: (try? await joinedTask) ?? !rows.isEmpty,
            weekStart: rows.first?.weekStart,
            rows: rows.compactMap { row in byId[row.userId].map { LeagueEntry(row: row, person: $0) } }
        )
    }

    /// Your duels: invitations, the ones running (with the score so far) and the last month's results.
    func myDuels() async throws -> [Duel] {
        let rows: [DuelRow] = try await client.rpc("my_duels").execute().value
        guard !rows.isEmpty else { return [] }
        let bookIds = Array(Set(rows.compactMap(\.bookId)))
        async let peopleTask = people(rows.flatMap { [$0.challengerId, $0.opponentId] })
        var books: [Duel.Book] = []
        if !bookIds.isEmpty {
            let found: [Duel.Book]? = try? await client
                .from("books")
                .select("id, title, authors, cover_url:shown_cover")
                .in("id", values: bookIds.map(\.uuidString))
                .execute()
                .value
            books = found ?? []
        }
        let byId = try await peopleTask
        let bookById = Dictionary(books.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return rows.compactMap { row in
            guard let challenger = byId[row.challengerId], let opponent = byId[row.opponentId] else { return nil }
            return Duel(row: row, challenger: challenger, opponent: opponent, book: row.bookId.flatMap { bookById[$0] })
        }
    }

    /// Challenge a friend. `lengthDays` for pages and days duels, `bookId` for a race to the end.
    func createDuel(opponent: UUID, metric: DuelMetric, lengthDays: Int?, bookId: UUID?) async throws {
        struct Params: Encodable {
            let p_opponent: UUID
            let p_metric: String
            let p_length_days: Int?
            let p_book: UUID?
            let p_tz: String

            // Nulls are sent, not left out, so the database sees every argument.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: Key.self)
                try c.encode(p_opponent, forKey: .p_opponent)
                try c.encode(p_metric, forKey: .p_metric)
                try c.encode(p_length_days, forKey: .p_length_days)
                try c.encode(p_book, forKey: .p_book)
                try c.encode(p_tz, forKey: .p_tz)
            }

            enum Key: String, CodingKey { case p_opponent, p_metric, p_length_days, p_book, p_tz }
        }
        do {
            try await client.rpc("create_duel", params: Params(
                p_opponent: opponent,
                p_metric: metric.rawValue,
                p_length_days: metric == .finish ? nil : (lengthDays ?? 7),
                p_book: metric == .finish ? bookId : nil,
                p_tz: TimeZone.current.identifier
            )).execute()
        } catch let error as PostgrestError where error.code == "22023" {
            throw SocialError.message(Competition.sentence(error.message, fallback: "That duel can't be started."))
        }
    }

    func respondToDuel(_ duelId: UUID, accept: Bool) async throws {
        struct Params: Encodable { let p_duel: UUID; let p_accept: Bool; let p_tz: String }
        do {
            try await client
                .rpc("respond_duel", params: Params(p_duel: duelId, p_accept: accept, p_tz: TimeZone.current.identifier))
                .execute()
        } catch let error as PostgrestError where error.code == "22023" {
            throw SocialError.message(Competition.sentence(error.message, fallback: "That invitation is no longer open."))
        }
    }

    func cancelDuel(_ duelId: UUID) async throws {
        struct Params: Encodable { let p_duel: UUID }
        do {
            try await client.rpc("cancel_duel", params: Params(p_duel: duelId)).execute()
        } catch let error as PostgrestError where error.code == "22023" {
            throw SocialError.message(Competition.sentence(error.message, fallback: "That duel can't be called off."))
        }
    }

    /// A club's quests: the ones running first, then the ones it completed (its seals).
    func clubQuests(clubId: UUID) async throws -> [QuestRow] {
        struct Params: Encodable { let p_club: UUID }
        return try await client.rpc("club_quests", params: Params(p_club: clubId)).execute().value
    }
}
