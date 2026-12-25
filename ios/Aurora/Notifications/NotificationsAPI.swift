import Foundation
import Supabase

/// Unread counts for the tab badges and the app icon.
struct NotificationBadges: Decodable, Equatable {
    var unread: Int = 0
    var friends: Int = 0
    var clubs: [String: Int] = [:]
    /// Conversations with something new, leaving out muted ones.
    var messages: Int = 0

    var clubsTotal: Int { clubs.values.reduce(0, +) }
}

extension NotificationBadges {
    private enum CodingKeys: String, CodingKey { case unread, friends, clubs, messages }

    /// A count the database doesn't send is none, never a reason to lose the others.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unread = try c.decodeIfPresent(Int.self, forKey: .unread) ?? 0
        friends = try c.decodeIfPresent(Int.self, forKey: .friends) ?? 0
        clubs = try c.decodeIfPresent([String: Int].self, forKey: .clubs) ?? [:]
        messages = try c.decodeIfPresent(Int.self, forKey: .messages) ?? 0
    }
}

extension AuroraAPI {
    func notifications(limit: Int = 60) async throws -> [AppNotification] {
        try await client
            .from("notifications")
            .select(Reads.notificationColumns)
            .order("updated_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    func notificationBadges() async throws -> NotificationBadges {
        try await client.rpc("notification_badges").execute().value
    }

    /// Marks these (or, with none, all) read.
    func markNotificationsRead(_ ids: [UUID]? = nil) async throws {
        struct Params: Encodable { let p_ids: [UUID]? }
        try await client.rpc("mark_notifications_read", params: Params(p_ids: ids)).execute()
    }

    /// "N new" per club book on a club page: comments you haven't seen since your last visit to
    /// that discussion (or unlocked by your reading since), the same count as the club card's.
    func clubDiscussionUnread(clubId: UUID) async throws -> [UUID: Int] {
        struct Params: Encodable { let p_club: UUID }
        struct Row: Decodable {
            let club_book_id: UUID
            let new_comments: Int
        }
        let rows: [Row] = try await client
            .rpc("club_discussion_new", params: Params(p_club: clubId))
            .execute()
            .value
        var counts: [UUID: Int] = [:]
        for row in rows where row.new_comments > 0 {
            counts[row.club_book_id] = row.new_comments
        }
        return counts
    }

    /// Marks read what's about a place the reader just opened.
    func markNotificationsSeen(club: UUID? = nil, clubBook: UUID? = nil, friends: Bool = false) async throws {
        struct Params: Encodable {
            let p_club: UUID?
            let p_club_book: UUID?
            let p_friends: Bool
        }
        try await client.rpc("mark_notifications_read_for", params: Params(p_club: club, p_club_book: clubBook, p_friends: friends)).execute()
    }

    func notifyPrefs() async throws -> NotifyPrefs {
        let userId = try await currentUserId()
        struct Row: Decodable { let notify: [String: NotifyPrefs.PartialChannels]? }
        let rows: [Row] = try await client
            .from("user_settings")
            .select("notify")
            .eq("user_id", value: userId.uuidString)
            .limit(1)
            .execute()
            .value
        return NotifyPrefs(stored: rows.first?.notify)
    }

    func saveNotifyPrefs(_ prefs: NotifyPrefs) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let notify: [String: NotifyPrefs.Channels]
        }
        try await client
            .from("user_settings")
            .upsert(Row(user_id: userId, notify: prefs.values), onConflict: "user_id")
            .execute()
    }

    /// Push and email write meeting times in this zone.
    func saveTimeZone(_ zone: String) async throws {
        let userId = try await currentUserId()
        struct Row: Encodable {
            let user_id: UUID
            let time_zone: String
        }
        try await client
            .from("user_settings")
            .upsert(Row(user_id: userId, time_zone: zone), onConflict: "user_id")
            .execute()
    }

    func registerPushDevice(token: String, environment: String, appVersion: String?) async throws {
        struct Params: Encodable {
            let p_token: String
            let p_environment: String
            let p_app_version: String?
        }
        try await client.rpc("register_push_device", params: Params(p_token: token, p_environment: environment, p_app_version: appVersion)).execute()
    }

    func unregisterPushDevice(token: String) async throws {
        struct Params: Encodable { let p_token: String }
        try await client.rpc("unregister_push_device", params: Params(p_token: token)).execute()
    }
}
