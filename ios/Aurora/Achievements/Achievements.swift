import Foundation
import Supabase
import SwiftUI

// Achievements. Thresholds and awarding live in the database (public.achievements,
// sync_achievements, achievement_board), so the website and the app agree. This file only
// says how each one reads, mirroring src/domain/achievements.ts.

enum AchievementCategory: String, Decodable, CaseIterable {
    case milestones, range, social, competition, hidden

    var title: String {
        switch self {
        case .milestones: "Milestones"
        case .range: "Range"
        case .social: "Friends and clubs"
        case .competition: "Competition"
        case .hidden: "Surprises"
        }
    }
}

struct AchievementCopy {
    let name: String
    /// SF Symbol in the middle of the stamp.
    let symbol: String
    let goal: (Int) -> String
}

enum Achievements {
    private static func n(_ v: Int) -> String { v.formatted(.number) }
    private static func plural(_ v: Int, _ one: String, _ many: String? = nil) -> String {
        "\(n(v)) \(v == 1 ? one : (many ?? one + "s"))"
    }

    static let all: [String: AchievementCopy] = [
        "beginnings": .init(name: "Beginnings", symbol: "book.fill") { _ in "Start your first book" },
        "bookworm": .init(name: "Bookworm", symbol: "books.vertical.fill") { $0 == 1 ? "Finish your first book" : "Finish \(Achievements.plural($0, "book"))" },
        "page_turner": .init(name: "Page turner", symbol: "book.pages.fill") { "Read \(Achievements.n($0)) pages, in any format" },
        "on_a_roll": .init(name: "On a roll", symbol: "flame.fill") { "Read \(Achievements.n($0)) days in a row" },
        "ring_closer": .init(name: "Ring closer", symbol: "circle.circle.fill") { "Close your daily ring on \(Achievements.plural($0, "day"))" },
        "regular": .init(name: "Regular", symbol: "calendar") { "Read on 5 days a week, \(Achievements.plural($0, "week"))" },
        "goal_getter": .init(name: "Goal getter", symbol: "star.fill") { _ in "Reach your yearly reading goal" },
        "overachiever": .init(name: "Overachiever", symbol: "star.circle.fill") { _ in "Beat your yearly goal by half again" },
        "every_which_way": .init(name: "Every which way", symbol: "square.stack.3d.up.fill") { _ in "Finish a book on paper, as an ebook and as an audiobook" },
        "read_and_listen": .init(name: "Read and listen", symbol: "headphones") { _ in "Read and listen to the same book" },
        "doorstopper": .init(name: "Doorstopper", symbol: "door.left.hand.closed") { _ in "Finish a book of 600 pages or more" },
        "quick_read": .init(name: "Quick read", symbol: "hare.fill") { _ in "Finish a book under 150 pages" },
        "time_traveller": .init(name: "Time traveler", symbol: "hourglass") { _ in "Finish a book first published before 1900" },
        "series_finisher": .init(name: "Series finisher", symbol: "list.number") { _ in "Finish every book in a series" },
        "back_for_more": .init(name: "Back for more", symbol: "arrow.counterclockwise") { _ in "Read a book again, start to finish" },
        "explorer": .init(name: "Explorer", symbol: "safari.fill") { "Finish books in \(Achievements.n($0)) different genres" },
        "cheerleader": .init(name: "Cheerleader", symbol: "hands.clap.fill") { "Cheer your friends on \(Achievements.plural($0, "time"))" },
        "crowd_favourite": .init(name: "Crowd favorite", symbol: "heart.fill") { "Get \(Achievements.plural($0, "cheer")) from friends" },
        "ready_for_book_club": .init(name: "Ready for book club", symbol: "cup.and.saucer.fill") { _ in "Finish the club read before the meeting" },
        "perfect_attendance": .init(name: "Perfect attendance", symbol: "checkmark.seal.fill") { "Say you're going and finish the club read for \(Achievements.plural($0, "meeting"))" },
        "conversation_starter": .init(name: "Conversation starter", symbol: "bubble.left.and.bubble.right.fill") { "Start \(Achievements.plural($0, "discussion")) that get a reply" },
        "matchmaker": .init(name: "Matchmaker", symbol: "link") { _ in "A book from your club's wishlist overlap wins the vote" },
        "kingmaker": .init(name: "Kingmaker", symbol: "crown.fill") { _ in "Nominate the book that wins a club vote" },
        "recruiter": .init(name: "Recruiter", symbol: "envelope.open.fill") { _ in "Invite someone who joins your club and shelves a book" },
        "buddy_read": .init(name: "Buddy read", symbol: "person.2.fill") { _ in "Finish a book within a week of a friend" },
        "founding_member": .init(name: "Founding member", symbol: "house.fill") { _ in "Join a club in its first month and stay a year" },
        "pace_setter": .init(name: "Pace setter", symbol: "figure.run") { _ in "Be furthest along in the club read when the meeting starts" },
        "photo_finish": .init(name: "Photo finish", symbol: "camera.fill") { _ in "Finish a club read within an hour of another member" },
        "league_champion": .init(name: "League champion", symbol: "trophy.fill") { $0 == 1 ? "Finish a week on top of your friend league" : "Top your friend league for \(Achievements.plural($0, "week"))" },
        "duelist": .init(name: "Duelist", symbol: "bolt.fill") { $0 == 1 ? "Win a duel" : "Win \(Achievements.plural($0, "duel"))" },
        "good_sport": .init(name: "Good sport", symbol: "hand.thumbsup.fill") { _ in "Lose 5 duels and challenge someone again" },
        "quest_party": .init(name: "Quest party", symbol: "flag.2.crossed.fill") { $0 == 1 ? "Help your club complete a quest" : "Help your club complete \(Achievements.plural($0, "quest"))" },
        "critic": .init(name: "Critic", symbol: "pencil.line") { $0 == 1 ? "Write your first review" : "Write \(Achievements.plural($0, "review"))" },
        "night_owl": .init(name: "Night owl", symbol: "moon.stars.fill") { _ in "Read between midnight and 4 am" },
        "early_bird": .init(name: "Early bird", symbol: "sunrise.fill") { _ in "Read between 4 and 6 am" },
        "weekend_binge": .init(name: "Weekend binge", symbol: "sparkles") { "Read \(Achievements.n($0)) pages over one weekend" },
        "comeback": .init(name: "Comeback", symbol: "arrow.uturn.backward") { _ in "Pick reading back up after a month away" },
        "know_when_to_fold": .init(name: "Know when to fold", symbol: "flag.fill") { _ in "Put down a book that wasn't for you" },
        "new_year": .init(name: "New year, new shelf", symbol: "party.popper.fill") { _ in "Read on the first day of the year" },
    ]

    static func copy(for key: String) -> AchievementCopy {
        all[key] ?? .init(name: key, symbol: "seal.fill") { _ in "" }
    }

    /// Bronze, silver and gold up the levels; the top level is aurora; one-off ones are gold.
    static func tone(level: Int, of levelCount: Int) -> StampTone {
        if level <= 0 { return .locked }
        if levelCount <= 1 { return .gold }
        if level >= levelCount { return .aurora }
        let tones: [StampTone] = [.bronze, .silver, .gold]
        return tones[min(2, (level - 1) * 3 / (levelCount - 1))]
    }

    static func unlockTitle(key: String, level: Int, levelCount: Int, yearly: Bool) -> String {
        let name = copy(for: key).name
        if yearly { return "\(name) \(level)" }
        return levelCount > 1 && level > 1 ? "\(name), Level \(level)" : name
    }
}

enum StampTone {
    case locked, bronze, silver, gold, aurora
}

/// One row of public.achievement_board().
struct AchievementBoardEntry: Decodable, Identifiable, Hashable {
    let key: String
    let category: AchievementCategory
    let position: Int
    let thresholds: [Int]
    let yearly: Bool
    let hidden: Bool
    let value: Double
    /// Levels reached, or years for yearly achievements.
    let levels: [Int]
    let earnedAt: String?
    let pinned: Bool

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, category, position, thresholds, yearly, hidden, value, levels
        case earnedAt = "earned_at"
        case pinned
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        category = (try? c.decode(AchievementCategory.self, forKey: .category)) ?? .milestones
        position = try c.decode(Int.self, forKey: .position)
        thresholds = try c.decode([Int].self, forKey: .thresholds)
        yearly = try c.decode(Bool.self, forKey: .yearly)
        hidden = try c.decode(Bool.self, forKey: .hidden)
        // numeric arrives as a number or, from some clients, a string.
        if let d = try? c.decode(Double.self, forKey: .value) {
            value = d
        } else {
            value = Double((try? c.decode(String.self, forKey: .value)) ?? "0") ?? 0
        }
        levels = (try? c.decode([Int].self, forKey: .levels)) ?? []
        earnedAt = try? c.decode(String.self, forKey: .earnedAt)
        pinned = (try? c.decode(Bool.self, forKey: .pinned)) ?? false
    }

    var copy: AchievementCopy { Achievements.copy(for: key) }
    var levelCount: Int { yearly ? 1 : thresholds.count }
    /// Highest level reached (0 if none); for yearly ones, how many years.
    var level: Int { yearly ? levels.count : (levels.last ?? 0) }
    var earned: Bool { level > 0 }
    var tone: StampTone { yearly ? (earned ? .gold : .locked) : Achievements.tone(level: level, of: levelCount) }

    /// What the next level takes, or nil when every level is reached.
    var next: (goal: String, value: Double, target: Int, fraction: Double)? {
        let threshold: Int? = yearly ? (earned ? nil : 1) : (level < thresholds.count ? thresholds[level] : nil)
        guard let threshold else { return nil }
        return (copy.goal(threshold), min(value, Double(threshold)), threshold, max(0, min(1, value / Double(threshold))))
    }

    var earnedText: String? {
        guard earned else { return nil }
        if yearly { return "\(copy.goal(1)): \(levels.map(String.init).joined(separator: ", "))" }
        return copy.goal(thresholds[level - 1])
    }

    var earnedDate: Date? {
        guard let earnedAt else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: earnedAt) ?? ISO8601DateFormatter().date(from: earnedAt)
    }

    private var rank: Int {
        switch tone {
        case .aurora: 4
        case .gold: 3
        case .silver: 2
        default: 1
        }
    }

    /// The front of the trophy case: pinned first, then newest, then highest tier.
    static func showcase(_ entries: [AchievementBoardEntry], count: Int = 3) -> [AchievementBoardEntry] {
        Array(
            entries.filter(\.earned).sorted { a, b in
                if a.pinned != b.pinned { return a.pinned }
                let ea = a.earnedAt ?? "", eb = b.earnedAt ?? ""
                if ea != eb { return ea > eb }
                return a.rank > b.rank
            }.prefix(count)
        )
    }
}

/// A newly earned achievement from sync_achievements().
struct AchievementUnlock: Decodable, Identifiable, Hashable {
    let key: String
    let level: Int
    let backfilled: Bool

    var id: String { "\(key)-\(level)" }
}

/// A friend's new achievement, for the friends feed (public.achievement_feed()).
struct AchievementFeedItem: Identifiable {
    let id: Int
    let user: Person
    let key: String
    let level: Int
    let levelCount: Int
    let yearly: Bool
    let earnedAt: String
    var cheers: [CheerRow]

    var title: String { Achievements.unlockTitle(key: key, level: level, levelCount: levelCount, yearly: yearly) }
    var tone: StampTone { yearly ? .gold : Achievements.tone(level: level, of: levelCount) }
}

/// Mirrors src/app/(app)/achievement-actions.ts and getAchievementFeed in src/lib/data.ts.
extension AuroraAPI {
    /// Achievements friends earned in the last two weeks (never the first-day backfill).
    func achievementFeed(userIds: [UUID], limit: Int = 20) async throws -> [AchievementFeedItem] {
        guard !userIds.isEmpty else { return [] }
        struct Params: Encodable { let p_users: [UUID]; let p_days: Int; let p_limit: Int }
        struct Row: Decodable {
            let id: Int
            let user_id: UUID
            let key: String
            let level: Int
            let level_count: Int
            let yearly: Bool
            let earned_at: String
            let cheers: [CheerRow]?
        }
        let rows: [Row] = try await client
            .rpc("achievement_feed", params: Params(p_users: userIds, p_days: 14, p_limit: limit))
            .execute()
            .value
        guard !rows.isEmpty else { return [] }
        let people: [Person] = try await client
            .from("profiles")
            .select("id, username, display_name, avatar_url")
            .in("id", values: Array(Set(rows.map(\.user_id))).map(\.uuidString))
            .execute()
            .value
        let byId = Dictionary(people.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return rows.compactMap { r in
            guard let user = byId[r.user_id] else { return nil }
            return AchievementFeedItem(
                id: r.id, user: user, key: r.key, level: r.level, levelCount: r.level_count,
                yearly: r.yearly, earnedAt: r.earned_at, cheers: r.cheers ?? []
            )
        }
    }

    func setAchievementCheer(_ cheer: Cheer, on achievementId: Int, given: Bool) async throws {
        if given {
            struct New: Encodable { let user_achievement_id: Int; let emoji: String }
            do {
                try await client.from("cheers").insert(New(user_achievement_id: achievementId, emoji: cheer.rawValue)).execute()
            } catch let error as PostgrestError where error.code == "23505" {
                // Already cheered (double tap).
            }
        } else {
            let me = try await currentUserId()
            try await client
                .from("cheers")
                .delete()
                .eq("user_achievement_id", value: achievementId)
                .eq("emoji", value: cheer.rawValue)
                .eq("from_user", value: me.uuidString)
                .execute()
        }
    }

    func achievementBoard(userId: UUID) async throws -> [AchievementBoardEntry] {
        struct Params: Encodable { let p_user: UUID; let p_tz: String }
        return try await client
            .rpc("achievement_board", params: Params(p_user: userId, p_tz: TimeZone.current.identifier))
            .execute()
            .value
    }

    /// Award anything newly reached; returns everything not yet seen.
    func syncAchievements() async throws -> [AchievementUnlock] {
        struct Params: Encodable { let p_tz: String }
        return try await client.rpc("sync_achievements", params: Params(p_tz: TimeZone.current.identifier)).execute().value
    }

    /// Thresholds and yearly flags, to title unlocks.
    func achievementCatalog() async throws -> [String: (thresholds: [Int], yearly: Bool)] {
        struct Row: Decodable { let key: String; let thresholds: [Int]; let yearly: Bool }
        let rows: [Row] = try await client.from("achievements").select("key, thresholds, yearly").execute().value
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.key, (thresholds: $0.thresholds, yearly: $0.yearly)) })
    }

    func markAchievementsSeen() async throws {
        try await client.rpc("mark_achievements_seen").execute()
    }

    /// Up to three earned achievements shown first on your profile.
    func setPinnedAchievements(_ keys: [String]) async throws {
        struct Params: Encodable { let p_keys: [String] }
        try await client.rpc("set_pinned_achievements", params: Params(p_keys: keys)).execute()
    }
}
