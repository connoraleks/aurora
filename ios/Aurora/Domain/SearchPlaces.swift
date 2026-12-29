import Foundation

/// Places in the app that Search can take you to, among its results (SEARCH_PLACES in
/// src/domain/search.ts has the shared ones, with the same titles and keywords).
enum SearchPlace: String, CaseIterable, Identifiable, Hashable, Codable {
    // Shared with the website.
    case importBooks, settings, theme, makeItYours, discover, awards, messages, notifications, whatsNew, startClub, stats, numbers, readingGoal, clubGoal
    // Only on iPhone and iPad.
    case importFile, places, audible, widgets

    var id: String { rawValue }

    var title: String {
        switch self {
        case .importBooks: "Import from Goodreads and more"
        case .settings: "Settings"
        case .theme: "Theme and colors"
        case .makeItYours: "Make it yours"
        case .discover: "Discover"
        case .awards: "Book awards"
        case .messages: "Messages"
        case .notifications: "Notifications"
        case .whatsNew: "What's new"
        case .startClub: "Start a club"
        case .stats: "Reading stats"
        case .numbers: "Your books in numbers"
        case .readingGoal: "Goals"
        case .clubGoal: "Club goal"
        case .importFile: "Import a book, comic or audiobook"
        case .places: "Where your books live"
        case .audible: "Log Audible from a screenshot"
        case .widgets: "Widgets"
        }
    }

    /// Other words people might type for it.
    var keywords: String {
        switch self {
        case .importBooks: "import goodreads storygraph hardcover audible csv"
        case .settings: "account profile photo picture avatar password"
        case .theme: "theme dark light mode night paper background backdrop glow accent color font bookcase bookshelf"
        case .makeItYours: "customize personalize walkthrough bookcase shelf"
        case .discover: "suggestions recommendations"
        case .awards: "prize winners nominees pulitzer booker hugo nebula edgar newbery national"
        case .messages: "chat message friend dm text inbox"
        case .notifications: "alerts"
        case .whatsNew: "updates changes"
        case .startClub: "new create club"
        case .stats: "stats streak pages time"
        case .numbers: "numbers genres decades ratings"
        case .readingGoal: "reading goal yearly daily challenge target"
        case .clubGoal: "goal club challenge"
        case .importFile: "file epub cbz cbr pdf audiobook m4b mp3"
        case .places: "folder files icloud home server audiobookshelf storage download connect"
        case .audible: "audible audiobook screenshot"
        case .widgets: "widget home screen lock screen"
        }
    }

    var symbol: String {
        switch self {
        case .importBooks: "square.and.arrow.down"
        case .settings: "gearshape"
        case .theme: "paintpalette"
        case .makeItYours: "wand.and.stars"
        case .discover: "sparkles"
        case .awards: "trophy"
        case .messages: "bubble.left.and.bubble.right"
        case .notifications: "bell"
        case .whatsNew: "gift"
        case .startClub: "person.2"
        case .stats: "chart.bar"
        case .numbers: "chart.bar.xaxis"
        case .readingGoal: "target"
        case .clubGoal: "flag"
        case .importFile: "doc.badge.plus"
        case .places: "externaldrive"
        case .audible: "headphones"
        case .widgets: "square.grid.2x2"
        }
    }
}

extension SearchMatch {
    /// Places whose title or keywords fit what you typed, title matches first (matchPlaces on
    /// the website).
    static func places(_ query: String, limit: Int = 3) -> [SearchPlace] {
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).count >= minQuery else { return [] }
        return best(SearchPlace.allCases, limit: limit) { score(query, title: $0.title, others: [$0.keywords]) }
    }
}
