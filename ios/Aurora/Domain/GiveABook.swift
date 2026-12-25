import Foundation

/// A friend a book can be given to, from the menu on their bookcase: "Give to Priya".
struct GiftFriend: Hashable {
    let username: String
    let firstName: String

    /// Whether their copy gets "Give to …": a book they want to read. Comics have no store
    /// here, as in "Get a copy". Mirrors canGive in src/domain/give-a-book.ts.
    static func canGive(status: String, isComic: Bool) -> Bool {
        status == "want_to_read" && !isComic
    }
}

/// The ways to give a friend a book, exactly as the website's API sends them
/// (GET /api/v1/books/:id/gift), so stores and wording can change without an app release.
struct BookGift: Decodable, Equatable {
    struct Choice: Decodable, Equatable, Identifiable {
        let id: String
        /// What the friend gets: "Print book".
        let kind: String
        let store: String
        let monogram: String
        let detail: String
        let url: String

        /// Only an https page is ever opened.
        var destination: URL? {
            guard let url = URL(string: url), url.scheme == "https" else { return nil }
            return url
        }
    }

    let choices: [Choice]
    let footnote: String
}
