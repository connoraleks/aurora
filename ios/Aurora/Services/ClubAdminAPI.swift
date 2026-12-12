import Foundation
import Supabase

/// Running a club: details, roles, removing people, leaving, handing over, deleting.
/// Mirrors src/app/(app)/clubs/[clubId]/settings/actions.ts; the database checks every rule.
extension AuroraAPI {
    func updateClub(_ clubId: UUID, name: String, description: String) async throws {
        struct Update: Encodable {
            let name: String
            let description: String?
        }
        struct Row: Decodable { let id: UUID }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { throw SocialError.message("Give your club a name.") }
        guard n.count <= 80 else { throw SocialError.message("Keep the name under 80 characters.") }
        guard d.count <= 1000 else { throw SocialError.message("Keep the description under 1,000 characters.") }
        let rows: [Row] = try await client
            .from("clubs")
            .update(Update(name: n, description: d.isEmpty ? nil : d))
            .eq("id", value: clubId.uuidString)
            .select("id")
            .execute()
            .value
        if rows.isEmpty { throw SocialError.message("Only the owner and admins can change the club.") }
    }

    func setMemberRole(clubId: UUID, userId: UUID, role: ClubRole) async throws {
        struct Params: Encodable {
            let p_club: UUID
            let p_user: UUID
            let p_role: String
        }
        try await client.rpc("set_club_member_role", params: Params(p_club: clubId, p_user: userId, p_role: role.rawValue)).execute()
    }

    func transferClub(_ clubId: UUID, to userId: UUID) async throws {
        struct Params: Encodable {
            let p_club: UUID
            let p_new_owner: UUID
        }
        try await client.rpc("transfer_club_ownership", params: Params(p_club: clubId, p_new_owner: userId)).execute()
    }

    /// Removes someone, or yourself (leaving). Throws when the rules don't allow it.
    func removeMember(clubId: UUID, userId: UUID) async throws {
        struct Row: Decodable { let user_id: UUID }
        let rows: [Row] = try await client
            .from("club_memberships")
            .delete()
            .eq("club_id", value: clubId.uuidString)
            .eq("user_id", value: userId.uuidString)
            .select("user_id")
            .execute()
            .value
        if rows.isEmpty { throw SocialError.message("You can't remove them. If you own the club, hand it to someone else before leaving.") }
    }

    func deleteClub(_ clubId: UUID) async throws {
        struct Row: Decodable { let id: UUID }
        let rows: [Row] = try await client
            .from("clubs")
            .delete()
            .eq("id", value: clubId.uuidString)
            .select("id")
            .execute()
            .value
        if rows.isEmpty { throw SocialError.message("Only the owner can delete the club.") }
    }
}
