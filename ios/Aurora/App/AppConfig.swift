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

    /// Where the web app lives, for links out (e.g. a book's discussion).
    static let webURL = URL(string: "https://bookworms.connoraleks.com")!

    private static func string(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") || trimmed.contains("replace_me") ? nil : trimmed
    }
}
