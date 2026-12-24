import Foundation
import Supabase

/// The page friends can open without an account (user_settings.public_page and public_page()).
extension AuroraAPI {
    /// Your switch. Throws before its column is live, and when offline: the switch is left out then.
    func publicPageChoice() async throws -> PublicPageChoice {
        struct Row: Decodable {
            let public_page: Bool
            let shelf_visibility: String
        }
        let rows: [Row] = try await client
            .from("user_settings")
            .select("public_page, shelf_visibility")
            .eq("user_id", value: try await currentUserId().uuidString)
            .limit(1)
            .execute()
            .value
        return PublicPageChoice(isOn: rows.first?.public_page ?? false, shelfVisibility: rows.first?.shelf_visibility ?? AccountSettings.defaults.shelfVisibility)
    }

    func savePublicPage(_ on: Bool) async throws {
        struct Row: Encodable {
            let user_id: UUID
            let public_page: Bool
        }
        let row = Row(user_id: try await currentUserId(), public_page: on)
        try await client.from("user_settings").upsert(row, onConflict: "user_id", returning: .minimal).execute()
    }

    /// Someone's public page, or nil when it's closed (or nobody has that name, or there's a block).
    func publicPage(username: String) async throws -> PublicPage? {
        struct Params: Encodable { let p_username: String }
        return try await client.rpc("public_page", params: Params(p_username: username)).execute().value
    }
}
