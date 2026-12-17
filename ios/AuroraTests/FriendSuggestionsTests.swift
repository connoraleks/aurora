import XCTest
@testable import Aurora

final class FriendSuggestionsTests: XCTestCase {
    private let dana = Person(id: UUID(), username: "dana", displayName: "Dana Whitfield", avatarUrl: nil)

    private func suggestion(_ reason: FriendSuggestion.Reason, club: String? = nil, mutual: Int = 0) -> FriendSuggestion {
        FriendSuggestion(person: dana, reason: reason, clubName: club, mutualFriends: mutual)
    }

    func testSaysWhySomeoneIsSuggested() {
        XCTAssertEqual(suggestion(.invitedYou, club: "Night Owls", mutual: 3).label, "Invited you")
        XCTAssertEqual(suggestion(.joinedFromYou, club: "Night Owls").label, "Joined from your invite")
        XCTAssertEqual(suggestion(.club, club: "Night Owls", mutual: 2).label, "In Night Owls")
        XCTAssertEqual(suggestion(.club).label, "In one of your clubs")
        XCTAssertEqual(suggestion(.mutual, mutual: 2).label, "2 friends in common")
        XCTAssertEqual(suggestion(.mutual, mutual: 1).label, "1 friend in common")
        XCTAssertEqual(suggestion(.mutual).label, "Friend of a friend")
    }

    func testAddBackOnlyForWhoInvitedYou() {
        XCTAssertEqual(suggestion(.invitedYou).action, "Add back")
        XCTAssertEqual(suggestion(.joinedFromYou).action, "Add")
        XCTAssertEqual(suggestion(.club).action, "Add")
        XCTAssertEqual(suggestion(.mutual).action, "Add")
    }

    func testDecodesTheDatabaseRowsAndSkipsUnknownReasons() {
        let json = """
        [
          {"id": "8F1D8C6E-3B0A-4C59-9C1D-0D6A1B2C3D4E", "username": "dana", "display_name": "Dana Whitfield", "avatar_url": null,
           "reason": "club", "club_name": "Night Owls", "mutual_friends": 2},
          {"id": "9A2E9D7F-4C1B-4D6A-8D2E-1E7B2C3D4E5F", "username": "omar", "display_name": "Omar Haddad", "avatar_url": null,
           "reason": "taste", "club_name": null, "mutual_friends": 0},
          {"id": "7B3F0E8A-5D2C-4E7B-9E3F-2F8C3D4E5F6A", "username": "riley", "display_name": "Riley Tan", "avatar_url": null,
           "reason": "invited_you", "club_name": null, "mutual_friends": 0}
        ]
        """
        let rows = FriendSuggestion.decodeList(Data(json.utf8))
        XCTAssertEqual(rows.map(\.person.username), ["dana", "riley"])
        XCTAssertEqual(rows.first?.label, "In Night Owls")
        XCTAssertEqual(rows.first?.mutualFriends, 2)
        XCTAssertEqual(rows.last?.action, "Add back")
    }
}
