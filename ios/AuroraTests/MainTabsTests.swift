import XCTest
@testable import Aurora

/// The Social tab's switch and badges (mirrors src/domain/nav.test.ts).
final class MainTabsTests: XCTestCase {
    func testSocialOpensOnFriendsThenClubs() {
        XCTAssertEqual(SocialSection.allCases, [.friends, .clubs])
        XCTAssertEqual(SocialSection.allCases.map(\.title), ["Friends", "Clubs"])
    }

    func testSocialBadgeAddsClubsAndFriends() {
        let badges = NotificationBadges(unread: 9, friends: 2, clubs: ["a": 1, "b": 3])
        XCTAssertEqual(badges.socialTotal, 6)
        XCTAssertEqual(NotificationBadges().socialTotal, 0)
    }

    func testSwitchCountsEachHalf() {
        let badges = NotificationBadges(unread: 9, friends: 2, clubs: ["a": 1, "b": 3])
        XCTAssertEqual(badges.count(for: .clubs, open: .clubs), 4)
        XCTAssertEqual(badges.count(for: .friends, open: .clubs), 2)
    }

    func testOpenFriendsHalfShowsNoCount() {
        // Opening Friends marks its news read, so the count would only flash.
        let badges = NotificationBadges(unread: 2, friends: 2, clubs: [:])
        XCTAssertEqual(badges.count(for: .friends, open: .friends), 0)
        XCTAssertEqual(badges.count(for: .clubs, open: .friends), 0)
    }

    func testLinksStillNameBothHalves() {
        // Notifications and "What's new" buttons keep pointing at clubs or friends; the app
        // opens the Social tab on that half.
        XCTAssertEqual(AppNotification.destination(forPath: "/clubs"), .clubs)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends"), .friends)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends/league"), .league)
    }
}
