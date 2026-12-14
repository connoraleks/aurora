import Foundation

/// Bigger copies of Open Library covers for big displays (widgets, the book page, the
/// reader's full-screen cover). Open Library's -L covers are about 330x500; the website
/// finds the same art at full size (Open Library's original upload, or Hardcover's image for
/// that edition when it's the same picture: src/lib/cover-art.ts). Answers are kept on the
/// phone, so each cover is asked about once.
actor LargeCoverArt {
    static let shared = LargeCoverArt()

    /// Asks the website for a cover's large art (set once the app has an API client).
    private var lookup: (@Sendable (URL) async -> URL?)?
    private var known: [String: String]
    private var inFlight: [String: Task<URL?, Never>] = [:]
    private static let defaultsKey = "LargeCoverArt.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        known = defaults.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
    }

    func connect(_ lookup: @escaping @Sendable (URL) async -> URL?) {
        self.lookup = lookup
    }

    /// Whether a cover drawn this many pixels tall wants more than the -L copy has.
    static func wantsLarge(_ url: URL, maxPixels: Int) -> Bool {
        maxPixels > 700 && url.host == "covers.openlibrary.org" && url.path.hasSuffix("-L.jpg")
    }

    /// The large art for `url`, or `url` itself when there's none (or the website didn't answer).
    func url(for url: URL) async -> URL {
        let key = url.absoluteString
        if let hit = known[key], let large = URL(string: hit) { return large }
        if let running = inFlight[key] { return await running.value ?? url }
        guard let lookup else { return url }
        let task = Task { await lookup(url) }
        inFlight[key] = task
        let found = await task.value
        inFlight[key] = nil
        // Only answers are remembered; a failed lookup is tried again next time.
        if let found {
            known[key] = found.absoluteString
            defaults.set(known, forKey: Self.defaultsKey)
        }
        return found ?? url
    }
}

extension AuroraAPI {
    /// The biggest copy of the same cover art (GET /api/v1/covers/large), or nil on failure.
    func largeCoverURL(for url: URL) async -> URL? {
        struct Response: Decodable { let url: String }
        guard let data = try? await webRequest("api/v1/covers/large", query: [URLQueryItem(name: "url", value: url.absoluteString)]),
              let response = try? JSONDecoder().decode(Response.self, from: data),
              let large = URL(string: response.url),
              large.scheme == "https",
              large.host == "covers.openlibrary.org" || large.host == "assets.hardcover.app"
        else { return nil }
        return large
    }
}
