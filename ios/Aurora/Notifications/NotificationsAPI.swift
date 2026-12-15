import Foundation
import Supabase

/// Unread counts for the tab badges and the app icon.
struct NotificationBadges: Decodable, Equatable {
    var unread: Int = 0
    var friends: Int = 0
    var clubs: [String: Int] = [:]

    var clubsTotal: Int { clubs.values.reduce(0, +) }
}

extension AuroraAPI {
    func notifications(limit: Int = 60) async throws -> [AppNotification] {
        try await client
            .from("notifications")
            .select("id, kind, club_id, data, created_at, updated_at, read_at")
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

    /// Unread comment and reply notifications in one club, counted per club book. These keep the
    /// Clubs badge lit until that book's discussion is opened, so the club page shows where they are.
    func clubDiscussionUnread(clubId: UUID) async throws -> [UUID: Int] {
        let userId = try await currentUserId()
        struct Row: Decodable {
            let club_book_id: String?
            let count: String?
        }
        let rows: [Row] = try await client
            .from("notifications")
            .select("club_book_id:data->>club_book_id, count:data->>count")
            .eq("user_id", value: userId.uuidString)
            .eq("club_id", value: clubId.uuidString)
            .is("read_at", value: nil)
            .in("kind", values: ["reply", "discussion"])
            .limit(500)
            .execute()
            .value
        var counts: [UUID: Int] = [:]
        // New comments on one book are grouped into one notification with a running count.
        for row in rows {
            if let raw = row.club_book_id, let id = UUID(uuidString: raw) {
                counts[id, default: 0] += max(1, Int(row.count ?? "") ?? 1)
            }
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
