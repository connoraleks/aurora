import Foundation

/// A reading match: a picture for two friends, with how close their ratings are, the books they
/// both loved and the one they're furthest apart on. The website scores and draws it; this
/// holds its words. Mirrors READING_MATCH_SHARE in src/domain/reading-match.ts, whose test
/// checks they match.
enum ReadingMatch {
    /// On its button.
    static let label = "Reading match"
    /// The switch. Off by default: the picture leaves the app with a friend's ratings on it.
    static let names = "Show our first names"

    /// Under the picture.
    static func note(named: Bool) -> String {
        named
            ? "Shows both your first names and how close your ratings are on books you've both rated, never private ones. Check that your friend is happy to be named."
            : "Shows how close your ratings are on books you've both rated, never private ones. It says \"Me\" and \"A friend\" unless you show your names."
    }

    /// Read out for the picture.
    static let alt = "How well your ratings match your friend's, on a picture to share"

    static let fileName = "reading-match.png"
}
