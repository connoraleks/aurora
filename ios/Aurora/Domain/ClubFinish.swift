import Foundation

/// A club finish: a share picture of a book the club has finished, with everyone's rating as a
/// dot on one line, never whose it is. The website draws it; this holds its words. Mirrors
/// CLUB_FINISH in src/domain/club-finish.ts, whose test checks they match.
enum ClubFinish {
    /// On its button.
    static let label = "Share how we rated it"

    /// Under the picture.
    static let note = "Shows the club's name and each rating as a dot, never whose it is. Ratings of private books stay off."

    /// Read out for the picture.
    static let alt = "The book your club finished, with everyone's rating as a dot on one line"
}
