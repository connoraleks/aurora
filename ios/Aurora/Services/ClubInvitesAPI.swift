import Foundation
import Supabase

// Inviting people to a club inside the app. Mirrors src/domain/club-invites.ts and
// src/lib/club-invites.ts on the website; the rules live in the database
// (supabase/migrations/20270101000100_club_member_invites.sql).

/// Someone in the "Invite people" picker, and whether they can be invited.
struct ClubInviteOption: Decodable, Identifiable, Hashable {
    let id: UUID
    let username: String
    let displayName: String
    let avatarUrl: String?
    let isFriend: Bool
    var state: String

    enum CodingKeys: String, CodingKey {
        case id, username, state
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case isFriend = "is_friend"
    }

    var person: Person { Person(id: id, username: username, displayName: displayName, avatarUrl: avatarUrl) }
    var canInvite: Bool { state == "can_invite" }

    /// The small label beside someone who can't be invited right now.
    var stateLabel: String? {
        switch state {
        case "member": "In the club"
        case "invited": "Invited"
        case "declined": "Declined recently"
        case "unavailable": "Not taking invites"
        default: nil
        }
    }
}

/// An invite waiting for the reader's answer, with enough about the club to decide.
struct MyClubInvite: Decodable, Identifiable, Hashable {
    let id: UUID
    let clubId: UUID
    let clubName: String
    let clubDescription: String?
    let memberCount: Int
    let currentBookTitle: String?
    let currentBookCover: String?
    let inviterName: String?
    let inviterUsername: String?

    enum CodingKeys: String, CodingKey {
        case id
        case clubId = "club_id"
        case clubName = "club_name"
        case clubDescription = "club_description"
        case memberCount = "member_count"
        case currentBookTitle = "current_book_title"
        case currentBookCover = "current_book_cover"
        case inviterName = "inviter_name"
        case inviterUsername = "inviter_username"
    }

    /// "Ana invited you · 4 members · reading Piranesi".
    var summary: String {
        var parts = [inviterName.map { "\($0) invited you" } ?? "You're invited", "\(memberCount) \(memberCount == 1 ? "member" : "members")"]
        if let currentBookTitle { parts.append("reading \(currentBookTitle)") }
        return parts.joined(separator: " · ")
    }
}

/// An invite a club has sent that hasn't been answered.
struct PendingClubInvite: Decodable, Identifiable, Hashable {
    let id: UUID
    let inviteeId: UUID
    let username: String
    let displayName: String
    let avatarUrl: String?

    enum CodingKeys: String, CodingKey {
        case id, username
        case inviteeId = "invitee_id"
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
    }

    var person: Person { Person(id: inviteeId, username: username, displayName: displayName, avatarUrl: avatarUrl) }
}

extension AuroraAPI {
    /// Invites to clubs waiting for the reader's answer.
    func myClubInvites() async throws -> [MyClubInvite] {
        try await client.rpc("my_club_invites").execute().value
    }

    /// Friends when the query is empty, otherwise people matching it. Empty for non-admins.
    func clubInviteOptions(clubId: UUID, query: String = "") async throws -> [ClubInviteOption] {
        struct Params: Encodable {
            let p_club: UUID
            let p_query: String?
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        return try await client.rpc("club_invite_options", params: Params(p_club: clubId, p_query: q.isEmpty ? nil : String(q.prefix(60)))).execute().value
    }

    func clubPendingInvites(clubId: UUID) async throws -> [PendingClubInvite] {
        struct Params: Encodable { let p_club: UUID }
        return try await client.rpc("club_pending_invites", params: Params(p_club: clubId)).execute().value
    }

    /// Sends an in-app invite: they get a notification and accept or decline under Clubs.
    func inviteToClub(clubId: UUID, userId: UUID) async throws {
        struct Params: Encodable {
            let p_club: UUID
            let p_user: UUID
        }
        do {
            try await client.rpc("invite_to_club", params: Params(p_club: clubId, p_user: userId)).execute()
        } catch let error as PostgrestError {
            throw SocialError.message(Self.inviteErrorMessage(error.message))
        }
    }

    func cancelClubInvite(_ inviteId: UUID) async throws {
        struct Params: Encodable { let p_invite: UUID }
        try await client.rpc("cancel_club_invite", params: Params(p_invite: inviteId)).execute()
    }

    /// Accept (join as a member) or decline. Returns the club's id.
    @discardableResult
    func respondToClubInvite(_ inviteId: UUID, accept: Bool) async throws -> UUID {
        struct Params: Encodable {
            let p_invite: UUID
            let p_accept: Bool
        }
        do {
            let clubId: UUID = try await client.rpc("respond_to_club_invite", params: Params(p_invite: inviteId, p_accept: accept)).execute().value
            if accept { UsageStats.clubJoined(.inAppInvite) }
            return clubId
        } catch is PostgrestError {
            throw SocialError.message("That invite isn't open any more.")
        }
    }

    /// Undo after Decline: the invite waits for an answer again.
    func undoDeclineClubInvite(_ inviteId: UUID) async throws {
        struct Params: Encodable { let p_invite: UUID }
        do {
            try await client.rpc("undo_decline_club_invite", params: Params(p_invite: inviteId)).execute()
        } catch is PostgrestError {
            throw SocialError.message("That invite isn't open any more.")
        }
    }

    /// Said after declining, next to Undo. Same words as declinedNote in src/domain/club-invites.ts.
    static func declinedNote(_ clubName: String) -> String { "Declined. \(clubName) can invite you again in a week." }

    /// Same words as inviteErrorMessage in src/domain/club-invites.ts.
    static func inviteErrorMessage(_ message: String) -> String {
        let m = message.lowercased()
        if m.contains("already in this club") { return "They're already in this club." }
        if m.contains("already invited") { return "They already have an invite waiting." }
        if m.contains("declined recently") { return "They declined recently. You can invite them again in a few days." }
        if m.contains("too many invites") { return "That's a lot of invites for one day. Try again tomorrow." }
        if m.contains("only club admins") { return "Only club admins can invite people." }
        if m.contains("can't invite") { return "You can't invite this person." }
        return "Couldn't send that invite. Try again."
    }
}
