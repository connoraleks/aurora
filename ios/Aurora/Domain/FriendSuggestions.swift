import Foundation

/// Someone you likely already know and aren't friends with yet, for the "Suggested" rows under
/// the Friends search. The database decides who appears (friend_suggestions()): invite ties,
/// clubmates, friends of friends; never across a block, never someone who wouldn't take your
/// request. The labels mirror src/domain/friend-suggestions.ts.
struct FriendSuggestion: Decodable, Identifiable, Hashable {
    enum Reason: String, Decodable {
        case invitedYou = "invited_you"
        case joinedFromYou = "joined_from_you"
        case club
        case mutual
    }

    let person: Person
    let reason: Reason
    let clubName: String?
    let mutualFriends: Int

    var id: UUID { person.id }

    enum CodingKeys: String, CodingKey {
        case reason
        case clubName = "club_name"
        case mutualFriends = "mutual_friends"
    }

    init(person: Person, reason: Reason, clubName: String? = nil, mutualFriends: Int = 0) {
        self.person = person
        self.reason = reason
        self.clubName = clubName
        self.mutualFriends = mutualFriends
    }

    init(from decoder: Decoder) throws {
        person = try Person(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reason = try c.decode(Reason.self, forKey: .reason)
        clubName = try c.decodeIfPresent(String.self, forKey: .clubName)
        mutualFriends = try c.decodeIfPresent(Int.self, forKey: .mutualFriends) ?? 0
    }

    /// The line under their name.
    var label: String {
        switch reason {
        case .invitedYou: "Invited you"
        case .joinedFromYou: "Joined from your invite"
        case .club: clubName.map { "In \($0)" } ?? "In one of your clubs"
        case .mutual: Self.friendsInCommon(mutualFriends) ?? "Friend of a friend"
        }
    }

    /// "Add back" for the person who brought you in, "Add" for everyone else.
    var action: String { reason == .invitedYou ? "Add back" : "Add" }

    /// "2 friends in common", or nil when there are none.
    static func friendsInCommon(_ count: Int) -> String? {
        guard count >= 1 else { return nil }
        return "\(count) \(count == 1 ? "friend" : "friends") in common"
    }

    /// Rows the database may add later with a reason this build doesn't know are skipped
    /// instead of failing the whole list.
    static func decodeList(_ data: Data) -> [FriendSuggestion] {
        struct Lossy: Decodable {
            let value: FriendSuggestion?
            init(from decoder: Decoder) throws { value = try? FriendSuggestion(from: decoder) }
        }
        return ((try? JSONDecoder().decode([Lossy].self, from: data)) ?? []).compactMap(\.value)
    }
}
