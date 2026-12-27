import Foundation

/// Build-time settings, read from Info.plist (filled from Config/*.xcconfig).
enum AppConfig {
    static var supabaseURL: URL? {
        guard let host = string("AuroraSupabaseHost") else { return nil }
        // A local stack (e.g. "127.0.0.1:54321") runs over plain http.
        let scheme = host.hasPrefix("127.0.0.1") || host.hasPrefix("localhost") ? "http" : "https"
        return URL(string: "\(scheme)://\(host)")
    }

    static var supabaseKey: String? { string("AuroraSupabaseKey") }

    /// This app's key at Dropbox. Public: signing in there needs no secret (`Dropbox.Visit`). Without
    /// one the app doesn't mention Dropbox.
    static var dropboxKey: String? { string("AuroraDropboxKey") }

    /// Where the web app lives, for links out (e.g. a book's discussion).
    static let webURL = URL(string: "https://bookworms.live")!

    /// A book's page on the website: in the app for whoever has it, and the book with a way to join
    /// for everyone else. Chats show it as a Book Worms card.
    static func bookURL(_ bookId: UUID) -> URL {
        webURL.appending(path: "books/\(bookId.uuidString.lowercased())")
    }

    /// Book Worms on the App Store (the "update available" card falls back to it).
    static let appStoreURL = URL(string: "https://apps.apple.com/app/id6845326440")!

    /// Where people reach the humans behind Book Worms (same address as the website's /support).
    static let supportEmail = "support@bookworms.live"

    /// Where the book information comes from (mirrors DATA_CREDITS in src/domain/site.ts).
    static let dataCredits: [(name: String, url: URL)] = [
        ("Open Library", URL(string: "https://openlibrary.org")!),
        ("Google Books", URL(string: "https://books.google.com")!),
        ("Hardcover", URL(string: "https://hardcover.app")!),
        ("Metron", URL(string: "https://metron.cloud")!),
        ("Grand Comics Database", URL(string: "https://www.comics.org")!),
        ("Audnexus", URL(string: "https://audnex.us")!),
    ]

    private static func string(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") || trimmed.contains("replace_me") ? nil : trimmed
    }
}
