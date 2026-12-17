import Foundation
import Supabase

/// The finish moment's choice, kept with the account (user_settings.finish_moment), so the
/// website plays the same one.
extension AuroraAPI {
    /// Your choice. Throws before the finish moment column is live, and when offline; the
    /// app keeps the choice it last knew.
    func finishMoment() async throws -> FinishMomentStyle {
        struct Row: Decodable { let finish_moment: String }
        let rows: [Row] = try await client
            .from("user_settings")
            .select("finish_moment")
            .eq("user_id", value: try await currentUserId().uuidString)
            .limit(1)
            .execute()
            .value
        return FinishMomentStyle.parse(rows.first?.finish_moment)
    }

    func saveFinishMoment(_ style: FinishMomentStyle) async throws {
        struct Row: Encodable {
            let user_id: UUID
            let finish_moment: String
        }
        let row = Row(user_id: try await currentUserId(), finish_moment: style.rawValue)
        try await client.from("user_settings").upsert(row, onConflict: "user_id", returning: .minimal).execute()
    }
}
