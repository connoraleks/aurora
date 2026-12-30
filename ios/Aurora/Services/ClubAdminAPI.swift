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

    /// The day the club aims to finish a book by (YYYY-MM-DD); nil takes it away.
    func setClubFinishBy(clubId: UUID, clubBookId: UUID, day: String?) async throws {
        struct Update: Encodable {
            let finish_by: String?
            enum CodingKeys: CodingKey { case finish_by }
            // Written out so that no date is sent as null: left out, it would change nothing.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(finish_by, forKey: .finish_by)
            }
        }
        struct Row: Decodable { let id: UUID }
        let rows: [Row] = try await client
            .from("club_books")
            .update(Update(finish_by: day))
            .eq("id", value: clubBookId.uuidString)
            .eq("club_id", value: clubId.uuidString)
            .select("id")
            .execute()
            .value
        if rows.isEmpty { throw SocialError.message("Only the owner and admins can change the date.") }
    }

    /// A club's color, emblem and motto, read as a member. Asked apart from the club's own row so a
    /// screen never fails over its look: before the club look columns are live, or on any
    /// error, the club simply has none.
    func clubLook(_ clubId: UUID) async -> ClubLook {
        let rows: [ClubLook] = (try? await client.from("clubs").select(Reads.clubLookColumns).eq("id", value: clubId.uuidString).limit(1).execute().value) ?? []
        return rows.first ?? .empty
    }

    /// A club's superlatives as you may see them. Asked on its own so the club's page never
    /// fails over them: before the function is live, or on any error, the club simply has none.
    func clubSuperlatives(_ clubId: UUID) async -> ClubSuperlatives {
        struct Params: Encodable { let p_club: UUID }
        let answer: ClubSuperlatives? = try? await client.rpc("club_superlatives", params: Params(p_club: clubId)).execute().value
        return answer ?? .none
    }

    /// What the club has read, as you may see it: its numbers and the books members have in common.
    /// Asked on its own so the club's page never fails over it; nil on any error.
    func clubRoom(_ clubId: UUID) async -> ClubRoom? {
        struct Params: Encodable { let p_club: UUID; let p_tz: String }
        return try? await client.rpc("club_room", params: Params(p_club: clubId, p_tz: TimeZone.current.identifier)).execute().value
    }

    /// The shelf and keepsakes of the club's room. A room that can't be read has the ones it started with.
    func roomLook(_ clubId: UUID) async -> RoomLook {
        let rows: [RoomLook] = (try? await client.from("clubs").select(Reads.clubRoomColumns).eq("id", value: clubId.uuidString).limit(1).execute().value) ?? []
        return rows.first ?? RoomLook()
    }

    /// Saves how the club's room is decorated. The database checks that you may change the club, and
    /// that you have earned a keepsake you put out. Throws the words to show.
    func saveRoomLook(_ clubId: UUID, _ look: RoomLook) async throws {
        struct Update: Encodable {
            let room_shelf: String
            let room_keepsakes: [String]
        }
        struct Row: Decodable { let id: UUID }
        let rows: [Row]
        do {
            rows = try await client
                .from("clubs")
                .update(Update(room_shelf: look.shelf.rawValue, room_keepsakes: look.keepsakes.map(\.rawValue)))
                .eq("id", value: clubId.uuidString)
                .select("id")
                .execute()
                .value
        } catch {
            throw SocialError.message("\(error)".contains("keepsake") ? RoomWords.notEarned : RoomWords.notSaved)
        }
        if rows.isEmpty { throw SocialError.message(RoomWords.notSaved) }
    }

    /// Switches the club's superlatives on or off. Throws the words to show when you may not
    /// change the club.
    func saveClubSuperlatives(_ clubId: UUID, on: Bool) async throws {
        try await saveClubSwitch("superlatives", clubId, on: on, refused: "Only the owner and admins can switch superlatives on or off.")
    }

    /// The switches in a club's settings that its page doesn't already know.
    struct ClubSwitches: Decodable, Equatable {
        /// Whether the club has its chat.
        var chat: Bool
        /// Whether every member may share what the club is voting on (ClubShowing).
        var membersShare: Bool
        enum CodingKeys: String, CodingKey {
            case chat = "chat_on"
            case membersShare = "members_share"
        }
    }

    /// Nil when that can't be asked.
    func clubSwitches(_ clubId: UUID) async -> ClubSwitches? {
        let rows: [ClubSwitches]? = try? await client.from("clubs").select("chat_on, members_share").eq("id", value: clubId.uuidString).limit(1).execute().value
        return rows?.first
    }

    /// Switches the club's chat on or off. Throws the words to show when you may not change
    /// the club.
    func saveClubChat(_ clubId: UUID, on: Bool) async throws {
        try await saveClubSwitch("chat_on", clubId, on: on, refused: "Only the owner and admins can switch the chat on or off.")
    }

    /// Lets every member share what the club is voting on, or only its owner and admins.
    func saveMembersShare(_ clubId: UUID, on: Bool) async throws {
        try await saveClubSwitch("members_share", clubId, on: on, refused: ClubShowing.MembersShare.problem)
    }

    /// One of the club's on-off settings. No row comes back when you may not change the club.
    private func saveClubSwitch(_ column: String, _ clubId: UUID, on: Bool, refused: String) async throws {
        struct Row: Decodable { let id: UUID }
        let rows: [Row] = try await client
            .from("clubs")
            .update([column: on])
            .eq("id", value: clubId.uuidString)
            .select("id")
            .execute()
            .value
        if rows.isEmpty { throw SocialError.message(refused) }
    }

    /// What the club is voting on, or has up next, and whether you may share it. Nil when that
    /// can't be asked: the Share button is simply not there.
    func clubShowing(_ clubId: UUID) async -> ClubShowing? {
        struct Params: Encodable { let p_club: UUID }
        let answer: ClubShowing? = try? await client.rpc("club_showing", params: Params(p_club: clubId)).execute().value
        return answer
    }

    /// The picture and link that share what a club shows. The link is made here, or your last one
    /// that still works is found again.
    func shareClub(_ clubId: UUID, name: String, showing: ClubShowing) async throws -> ShareCard.Request {
        struct Params: Encodable { let p_club: UUID }
        do {
            let code: String = try await client.rpc("share_club_link", params: Params(p_club: clubId)).execute().value
            return ShareCard.Request(.clubShowing(clubId: clubId, clubName: name, stage: showing.stage, code: code))
        } catch {
            throw SocialError.message(ClubShowing.Share.refusal("\(error)"))
        }
    }

    /// The emblem and motto of every club you're in, keyed by club (clubs without either are left
    /// out). A list doesn't wear the clubs' colors, so it doesn't ask for them.
    func clubLooks() async -> [UUID: ClubLook] {
        struct Row: Decodable {
            let id: UUID
            let look: ClubLook
            enum CodingKeys: String, CodingKey { case id }
            init(from decoder: Decoder) throws {
                id = try decoder.container(keyedBy: CodingKeys.self).decode(UUID.self, forKey: .id)
                look = try ClubLook(from: decoder)
            }
        }
        // The database returns only your own clubs.
        let rows: [Row] = (try? await client.from("clubs").select("id, emblem, motto").execute().value) ?? []
        return Dictionary(rows.filter { !$0.look.isEmpty }.map { ($0.id, $0.look) }, uniquingKeysWith: { a, _ in a })
    }

    /// Saves the club's color, emblem and motto; a part the look doesn't have is removed. Throws the
    /// words to show when the emblem can't be printed or you may not change the club.
    func saveClubLook(_ clubId: UUID, _ look: ClubLook) async throws {
        if let problem = BookplateRules.problem(look.emblem) { throw SocialError.message(problem) }
        struct Update: Encodable {
            let emblem: Bookplate?
            let motto: String?
            let color: String?
            enum CodingKeys: String, CodingKey { case emblem, motto, color }
            // Written by hand so a part that was taken away is sent as null.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(emblem, forKey: .emblem)
                try c.encode(motto, forKey: .motto)
                try c.encode(color, forKey: .color)
            }
        }
        struct Row: Decodable { let id: UUID }
        let stored = look.stored
        let rows: [Row] = try await client
            .from("clubs")
            .update(Update(emblem: stored.emblem, motto: stored.motto.isEmpty ? nil : stored.motto, color: stored.color))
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
