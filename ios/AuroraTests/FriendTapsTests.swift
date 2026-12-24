import XCTest
@testable import Aurora

/// Friend taps shown before the server answers (`FriendTaps`).
final class FriendTapsTests: XCTestCase {
    private func link(_ name: String) -> FriendLink {
        FriendLink(person: Person(id: UUID(), username: name.lowercased(), displayName: name, avatarUrl: nil), friendshipId: UUID())
    }

    func testAnAcceptedRequestJoinsYourFriendsAtOnce() {
        let ada = link("Ada"), ben = link("Ben")
        let overview = FriendsOverview(friends: [ben], incoming: [ada])
        var taps = FriendTaps()
        _ = taps.begin(.accept(ada.friendshipId))
        let shown = taps.shown(overview)
        XCTAssertEqual(shown.friends, [ben, ada])
        XCTAssertTrue(shown.incoming.isEmpty)
    }

    func testADeclinedOrCanceledRequestLeavesAtOnce() {
        let ada = link("Ada"), ben = link("Ben")
        let overview = FriendsOverview(incoming: [ada], outgoing: [ben])
        var taps = FriendTaps()
        _ = taps.begin(.remove(ada.friendshipId))
        _ = taps.begin(.remove(ben.friendshipId))
        let shown = taps.shown(overview)
        XCTAssertTrue(shown.incoming.isEmpty)
        XCTAssertTrue(shown.outgoing.isEmpty)
    }

    func testATapThatFailedIsTakenBackWithoutTouchingTheOthers() {
        let ada = link("Ada"), ben = link("Ben")
        let overview = FriendsOverview(incoming: [ada, ben])
        var taps = FriendTaps()
        let first = taps.begin(.accept(ada.friendshipId))
        _ = taps.begin(.remove(ben.friendshipId))
        // The first tap fails while the second is still on its way.
        taps.end(first)
        let shown = taps.shown(overview)
        XCTAssertEqual(shown.incoming, [ada])
        XCTAssertTrue(shown.friends.isEmpty)
        XCTAssertFalse(taps.isEmpty)
    }

    func testATapTheServerAlreadyCountedChangesNothing() {
        let ada = link("Ada")
        // The fresh lists arrive before the tap is let go: Ada is a friend already.
        let fresh = FriendsOverview(friends: [ada])
        var taps = FriendTaps()
        _ = taps.begin(.accept(ada.friendshipId))
        XCTAssertEqual(taps.shown(fresh).friends, [ada])
    }

    func testARequestOnItsWayReadsAsRequested() {
        let someone = UUID()
        var taps = FriendTaps()
        XCTAssertFalse(taps.isRequesting(someone))
        let key = taps.begin(.request(someone))
        XCTAssertTrue(taps.isRequesting(someone))
        XCTAssertFalse(taps.isRequesting(UUID()))
        taps.end(key)
        XCTAssertFalse(taps.isRequesting(someone))
        XCTAssertTrue(taps.isEmpty)
    }

    func testAProfilesButtonsFollowTheTap() {
        let them = UUID(), friendship = UUID()
        var taps = FriendTaps()

        // Add friend: a request that can't be canceled until the server has made it.
        let add = taps.begin(.request(them))
        let asked = taps.shown(nil, of: them)
        XCTAssertEqual(asked?.id, FriendTaps.unsent)
        XCTAssertEqual(asked?.status, "pending")
        XCTAssertEqual(asked?.incoming, false)
        XCTAssertNil(taps.shown(nil, of: UUID()))
        taps.end(add)

        // Accept their request.
        let theirs = PersonPage.Friendship(id: friendship, status: "pending", incoming: true)
        let accept = taps.begin(.accept(friendship))
        XCTAssertEqual(taps.shown(theirs, of: them)?.status, "accepted")
        taps.end(accept)

        // Decline it.
        _ = taps.begin(.remove(friendship))
        XCTAssertNil(taps.shown(theirs, of: them))
    }
}
