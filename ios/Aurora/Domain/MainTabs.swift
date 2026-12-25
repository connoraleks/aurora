import Foundation

/// The parts of the Social tab, in switch order. It opens on Friends. Same names and
/// order as the website's switch (src/domain/nav.ts, SOCIAL_SECTIONS).
enum SocialSection: String, CaseIterable, Identifiable, Hashable {
    case friends, clubs, messages

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clubs: "Clubs"
        case .friends: "Friends"
        case .messages: "Messages"
        }
    }
}

extension NotificationBadges {
    /// The Social tab's badge: everything new in your clubs, friend requests and duels,
    /// and conversations with something new.
    var socialTotal: Int { max(0, clubsTotal) + max(0, friends) + max(0, messages) }

    /// The count beside each part of Social's switch. Friends shows none while it's the one
    /// open: opening it marks those read. Messages keeps its count until each chat is opened.
    func count(for section: SocialSection, open: SocialSection) -> Int {
        switch section {
        case .clubs: max(0, clubsTotal)
        case .friends: open == .friends ? 0 : max(0, friends)
        case .messages: max(0, messages)
        }
    }
}
