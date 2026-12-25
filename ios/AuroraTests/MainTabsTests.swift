import XCTest
@testable import Aurora

/// The Social tab's switch and badges (mirrors src/domain/nav.test.ts).
final class MainTabsTests: XCTestCase {
    func testSocialOpensOnFriendsThenClubsThenMessages() {
        XCTAssertEqual(SocialSection.allCases, [.friends, .clubs, .messages])
        XCTAssertEqual(SocialSection.allCases.map(\.title), ["Friends", "Clubs", "Messages"])
    }

    func testSocialBadgeAddsClubsFriendsAndMessages() {
        let badges = NotificationBadges(unread: 9, friends: 2, clubs: ["a": 1, "b": 3], messages: 4)
        XCTAssertEqual(badges.socialTotal, 10)
        XCTAssertEqual(NotificationBadges().socialTotal, 0)
    }

    func testSwitchCountsEachHalf() {
        let badges = NotificationBadges(unread: 9, friends: 2, clubs: ["a": 1, "b": 3])
        XCTAssertEqual(badges.count(for: .clubs, open: .clubs), 4)
        XCTAssertEqual(badges.count(for: .friends, open: .clubs), 2)
        XCTAssertEqual(badges.count(for: .messages, open: .clubs), 0)
    }

    func testMessagesKeepsItsCountWhileOpen() {
        // Each chat is read on its own, so opening the list clears nothing.
        let badges = NotificationBadges(messages: 3)
        XCTAssertEqual(badges.count(for: .messages, open: .messages), 3)
    }

    func testBadgesFromBeforeMessagesStillCount() throws {
        let badges = try JSONDecoder().decode(NotificationBadges.self, from: Data(#"{"unread": 5, "friends": 2, "clubs": {"a": 3}}"#.utf8))
        XCTAssertEqual(badges, NotificationBadges(unread: 5, friends: 2, clubs: ["a": 3], messages: 0))
        XCTAssertEqual(try JSONDecoder().decode(NotificationBadges.self, from: Data("{}".utf8)), NotificationBadges())
    }

    func testOpenFriendsHalfShowsNoCount() {
        // Opening Friends marks its news read, so the count would only flash.
        let badges = NotificationBadges(unread: 2, friends: 2, clubs: [:])
        XCTAssertEqual(badges.count(for: .friends, open: .friends), 0)
        XCTAssertEqual(badges.count(for: .clubs, open: .friends), 0)
    }

    func testLinksNameEachPart() {
        // Notifications and "What's new" buttons point at clubs, friends or messages; the app
        // opens the Social tab there.
        XCTAssertEqual(AppNotification.destination(forPath: "/clubs"), .clubs)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends"), .friends)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends/league"), .league)
        XCTAssertEqual(AppNotification.destination(forPath: "/messages"), .messages)
        let chat = UUID()
        XCTAssertEqual(AppNotification.destination(forPath: "/messages/\(chat.uuidString.lowercased())"), .chat(chat))
    }
}
