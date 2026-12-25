import Foundation

/// "How did you hear about Book Worms?" on Set up your profile: one tap, skippable, fixed choices.
/// Same keys, labels and order as the website's HEARD_FROM (src/domain/signup-answers.ts);
/// src/domain/signup-answers.test.ts compares the two, so keep one case per line.
enum HeardFrom: String, CaseIterable, Identifiable {
    case friend = "friend"
    case club = "club"
    case appStore = "app_store"
    case social = "social"
    case reddit = "reddit"
    case search = "search"
    case other = "other"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .friend: "A friend"
        case .club: "My book club"
        case .appStore: "App Store"
        case .social: "Social media"
        case .reddit: "Reddit"
        case .search: "Web search"
        case .other: "Somewhere else"
        }
    }
}
