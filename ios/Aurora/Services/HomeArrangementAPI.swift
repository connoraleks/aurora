import Foundation
import Supabase

/// Arrange Home: the order of Home's cards and the ones switched off, kept with the account
/// (user_settings.home_order and home_hidden), so the website shows the same Home.
extension AuroraAPI {
    /// Your Home arrangement. Throws before the Arrange Home columns are live, and when
    /// offline; Home keeps what it last loaded.
    func homeArrangement() async throws -> HomeArrangement {
        struct Row: Decodable {
            let home_order: [String]
            let home_hidden: [String]
        }
        let rows: [Row] = try await client
            .from("user_settings")
            .select("home_order, home_hidden")
            .eq("user_id", value: try await currentUserId().uuidString)
            .limit(1)
            .execute()
            .value
        guard let row = rows.first else { return .usual }
        return HomeArrangement(order: row.home_order, hidden: row.home_hidden)
    }

    func saveHomeArrangement(_ home: HomeArrangement) async throws {
        struct Row: Encodable {
            let user_id: UUID
            let home_order: [String]
            let home_hidden: [String]
        }
        let stored = home.stored
        let row = Row(user_id: try await currentUserId(), home_order: stored.order, home_hidden: stored.hidden)
        try await client.from("user_settings").upsert(row, onConflict: "user_id", returning: .minimal).execute()
    }
}
