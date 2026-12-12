import Foundation
import Supabase
import SwiftUI

// Achievements. Thresholds and awarding live in the database (public.achievements,
// sync_achievements, achievement_board), so the website and the app agree. This file only
// says how each one reads, mirroring src/domain/achievements.ts.

enum AchievementCategory: String, Decodable, CaseIterable {
    case milestones, range, hidden

    var title: String {
        switch self {
        case .milestones: "Milestones"
        case .range: "Range"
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
        "time_traveller": .init(name: "Time traveller", symbol: "hourglass") { _ in "Finish a book first published before 1900" },
        "series_finisher": .init(name: "Series finisher", symbol: "list.number") { _ in "Finish every book in a series" },
        "back_for_more": .init(name: "Back for more", symbol: "arrow.counterclockwise") { _ in "Read a book again, start to finish" },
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
        return levelCount > 1 && level > 1 ? "\(name), level \(level)" : name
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

/// Mirrors src/app/(app)/achievement-actions.ts.
extension AuroraAPI {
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
