import Foundation

/// What a widget needs to save to the reader's account: the project's address and public key, and
/// the signed-in reader's current access token. The app writes it to the App Group whenever its
/// session starts or refreshes, and removes it on sign out. Only the short-lived access token is
/// shared, never the refresh token, so the widget can't change or extend the app's session; once
/// the token runs out (about an hour after the app last ran) widget logs wait for the app.
struct WidgetAuth: Codable, Equatable {
    let url: URL
    let key: String
    let token: String
    let expiresAt: Date

    /// Usable for a request starting now (with a minute to spare).
    func isValid(at now: Date = Date()) -> Bool { expiresAt.timeIntervalSince(now) > 60 }
}

/// A widget log that was taken back after it may already have reached the server.
struct WidgetUndo: Codable, Equatable {
    let shelfEntryId: UUID
    let createdAt: Date
}

/// Saves and deletes widget logs with plain HTTPS requests to Supabase's REST API, so the same
/// code runs in the widget extension (no Supabase SDK there) and in the app.
///
/// A widget log is identified by its book and the second it was made (`created_at`), not by the
/// row id, so a log is never saved twice (the app and the widget can both try) and Undo works
/// without waiting for the save to answer.
enum WidgetServer {
    enum Failure: Error { case status(Int) }

    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    static let timestamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Saves a log unless it's already there.
    static func save(_ log: WidgetLog, auth: WidgetAuth) async throws {
        if try await exists(entryId: log.shelfEntryId, createdAt: log.createdAt, auth: auth) { return }
        struct Event: Encodable {
            let user_book_id: UUID
            let format: String
            let percent: Double
            let page: Int?
            let position_seconds: Int?
            let chapter_label: String?
            let source: String
            let created_at: String
            /// The speed an Audible screenshot showed; left out when there's none.
            let measured: ReadingMeasure.Sent?
        }
        var request = self.request(auth: auth, query: [])
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(Event(
            user_book_id: log.shelfEntryId, format: log.format, percent: min(100, max(0, log.percent)),
            page: log.page, position_seconds: log.positionSeconds, chapter_label: log.chapterLabel.map { String($0.prefix(200)) },
            source: "manual",
            created_at: timestamp.string(from: log.createdAt),
            measured: ReadingMeasure.shown(speed: log.speed)
        ))
        try await send(request)
    }

    /// Deletes a saved log (the server then moves the book back to its previous log).
    static func delete(entryId: UUID, createdAt: Date, auth: WidgetAuth) async throws {
        var request = self.request(auth: auth, query: match(entryId: entryId, createdAt: createdAt))
        request.httpMethod = "DELETE"
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        try await send(request)
    }

    static func exists(entryId: UUID, createdAt: Date, auth: WidgetAuth) async throws -> Bool {
        var request = self.request(auth: auth, query: match(entryId: entryId, createdAt: createdAt) + [
            URLQueryItem(name: "select", value: "id"), URLQueryItem(name: "limit", value: "1"),
        ])
        request.httpMethod = "GET"
        let data = try await send(request)
        struct Row: Decodable { let id: Int }
        return !((try? JSONDecoder().decode([Row].self, from: data)) ?? []).isEmpty
    }

    private static func match(entryId: UUID, createdAt: Date) -> [URLQueryItem] {
        [
            URLQueryItem(name: "user_book_id", value: "eq.\(entryId.uuidString.lowercased())"),
            URLQueryItem(name: "created_at", value: "eq.\(timestamp.string(from: createdAt))"),
        ]
    }

    private static func request(auth: WidgetAuth, query: [URLQueryItem]) -> URLRequest {
        var components = URLComponents(url: auth.url.appending(path: "rest/v1/progress_events"), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        // "+" isn't escaped by URLComponents; timestamps here end in "Z", but be safe.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!)
        request.setValue(auth.key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(auth.token)", forHTTPHeaderField: "Authorization")
        return request
    }

    @discardableResult
    private static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Failure.status(status) }
        return data
    }
}
