import Foundation

/// The two halves of the Social tab, in switch order. It opens on Friends. Same names and
/// order as the website's switch (src/domain/nav.ts, SOCIAL_SECTIONS).
enum SocialSection: String, CaseIterable, Identifiable, Hashable {
    case friends, clubs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clubs: "Clubs"
        case .friends: "Friends"
        }
    }
}

extension NotificationBadges {
    /// The Social tab's badge: everything new in your clubs, plus friend requests and duels.
    var socialTotal: Int { max(0, clubsTotal) + max(0, friends) }

    /// The count beside each half of Social's switch. The Friends half shows none while it's
    /// the one open: opening it marks those read.
    func count(for section: SocialSection, open: SocialSection) -> Int {
        switch section {
        case .clubs: max(0, clubsTotal)
        case .friends: open == .friends ? 0 : max(0, friends)
        }
    }
}
