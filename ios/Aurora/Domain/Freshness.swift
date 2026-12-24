import Foundation

/// When Social (Friends and Clubs) reloads on its own: each time it comes into view (the tab,
/// the Friends | Clubs switch, back from a page) and when the app comes back to the front,
/// unless it loaded moments ago, so flipping between tabs doesn't refetch every time. Pull to
/// refresh always reloads. Same rule as the website (src/domain/freshness.ts).
enum Freshness {
    /// Automatic reloads closer together than this are skipped.
    static let socialGap: TimeInterval = 10

    /// True when something last loaded at `lastLoaded` should load again at `now`.
    static func needsReload(lastLoaded: Date?, now: Date = .now, gap: TimeInterval = socialGap) -> Bool {
        guard let lastLoaded else { return true }
        return now.timeIntervalSince(lastLoaded) >= gap
    }

    /// A new count arrived (a friend request, an invite, a duel): reload what's showing, but
    /// only when the count went up. Opening Friends marks its count read, and that drop
    /// shouldn't reload the page.
    static func countRose(from previous: Int?, to next: Int?) -> Bool {
        guard let previous, let next else { return false }
        return next > previous
    }

    /// Your own profile shows a copy of your library, so it loads again when your library
    /// changes under it. The mark is nil until the page is known to be yours. The page arriving
    /// is not a change: reloading on it fetched your whole profile twice each time it opened.
    static func markChanged(from previous: Int?, to next: Int?) -> Bool {
        guard let previous, let next else { return false }
        return previous != next
    }
}
