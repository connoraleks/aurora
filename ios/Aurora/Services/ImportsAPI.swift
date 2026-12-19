import Foundation

/// Where an export file came from. The website works it out from the file's columns.
enum ImportSource: String, CaseIterable, Identifiable {
    case goodreads, storygraph, hardcover, audible

    var id: String { rawValue }

    var label: String {
        switch self {
        case .goodreads: "Goodreads"
        case .storygraph: "StoryGraph"
        case .hardcover: "Hardcover"
        case .audible: "Audible"
        }
    }
}

/// A Goodreads, StoryGraph, Hardcover or Audible export read by the website (the app sends the file;
/// the website parses it, so both share one parser). The rows go back in batches untouched.
struct ParsedExport {
    struct Summary: Decodable {
        let total: Int
        let finished: Int
        let reading: Int
        let wantToRead: Int
        let didNotFinish: Int
        let reviews: Int
        let shelves: Int
    }

    let source: ImportSource
    let summary: Summary
    let skipped: Int
    /// Each row as JSON, passed back as is.
    let rows: [[String: Any]]

    /// The rows that will be sent with the reader's choices.
    func rowCount(wantToRead: Bool) -> Int {
        wantToRead ? rows.count : rows.filter { ($0["status"] as? String) != "want_to_read" }.count
    }
}

struct ImportChunkResult: Decodable {
    var added = 0
    var merged = 0
    var unsure = 0
    var failed = 0
}

struct ImportRecord: Decodable, Identifiable {
    let id: UUID
    let source: String
    let fileName: String?
    let added: Int
    let merged: Int
    let createdAt: String
    let undoneAt: String?

    enum CodingKeys: String, CodingKey {
        case id, source, added, merged
        case fileName = "file_name"
        case createdAt = "created_at"
        case undoneAt = "undone_at"
    }

    var sourceLabel: String {
        ImportSource(rawValue: source)?.label ?? source.capitalized
    }

    var date: Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: createdAt) ?? ISO8601DateFormatter().date(from: createdAt)
    }
}

/// An imported book matched by title and author, waiting for "Looks right" or "Wrong book".
struct ImportCheck: Decodable, Identifiable {
    struct Original: Decodable {
        let title: String?
        let authors: [String]?
    }
    struct Book: Decodable {
        let id: UUID
        let title: String
        let authors: [String]
        let coverUrl: String?
        let publishedYear: Int?
        enum CodingKeys: String, CodingKey {
            case id, title, authors
            case coverUrl = "cover_url"
            case publishedYear = "published_year"
        }
    }

    let id: UUID
    let importOriginal: Original?
    let book: Book

    enum CodingKeys: String, CodingKey {
        case id, book
        case importOriginal = "import_original"
    }
}

struct ImportsOverview: Decodable {
    var imports: [ImportRecord] = []
    var checks: [ImportCheck] = []
}

extension AuroraAPI {
    /// Calls a website import route, turning its `{error}` text into a message people can read.
    private func importRequest(_ path: String, query: [URLQueryItem] = [], method: String = "POST", body: Data? = nil, contentType: String = "application/json") async throws -> Data {
        let token = try await client.auth.session.accessToken
        let url = AppConfig.webURL.appending(path: path)
        var request = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query))
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 120
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Locale.preferredLanguages.prefix(3).joined(separator: ", "), forHTTPHeaderField: "Accept-Language")
        if body != nil { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw SocialError.message("Couldn't reach Book Worms. Check your connection and try again.")
        }
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            struct Failure: Decodable { let error: String }
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error
            throw SocialError.message(message ?? "Something went wrong. Try again.")
        }
        return data
    }

    static let unreadableExport = "Couldn't read that file. Choose the file Goodreads, StoryGraph, Hardcover or Amazon gave you."

    /// Sends an export file to be read, as it is: a CSV, or Amazon's Audible zip. `sources=all`
    /// says this build starts the import with the source it's told (older builds always started
    /// a Goodreads one); `audible=1` says it knows Audible files.
    func parseExport(_ file: Data, fileName: String) async throws -> ParsedExport {
        let data = try await importRequest(
            "api/v1/imports/parse",
            query: [
                URLQueryItem(name: "sources", value: "all"),
                URLQueryItem(name: "audible", value: "1"),
                URLQueryItem(name: "name", value: String(fileName.prefix(200))),
            ],
            body: file,
            contentType: "application/octet-stream"
        )
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["rows"] as? [[String: Any]],
              let source = (json["source"] as? String).flatMap(ImportSource.init(rawValue:)),
              let summaryJSON = json["summary"]
        else { throw SocialError.message(Self.unreadableExport) }
        let summary = try JSONDecoder().decode(ParsedExport.Summary.self, from: JSONSerialization.data(withJSONObject: summaryJSON))
        return ParsedExport(source: source, summary: summary, skipped: json["skipped"] as? Int ?? 0, rows: rows)
    }

    func startImport(source: ImportSource, fileName: String, total: Int) async throws -> UUID {
        struct Body: Encodable { let source: String; let fileName: String; let total: Int }
        struct Response: Decodable { let id: UUID }
        let data = try await importRequest("api/v1/imports", body: JSONEncoder().encode(Body(source: source.rawValue, fileName: fileName, total: total)))
        return try JSONDecoder().decode(Response.self, from: data).id
    }

    /// Matches and saves one batch (at most 25 rows).
    func importRows(_ importId: UUID, rows: [[String: Any]], wantToRead: Bool, reviews: Bool) async throws -> ImportChunkResult {
        let body: [String: Any] = ["rows": rows, "options": ["wantToRead": wantToRead, "reviews": reviews]]
        let data = try await importRequest("api/v1/imports/\(importId.uuidString.lowercased())/rows", body: JSONSerialization.data(withJSONObject: body))
        return try JSONDecoder().decode(ImportChunkResult.self, from: data)
    }

    func finishImport(_ importId: UUID) async throws {
        _ = try await importRequest("api/v1/imports/\(importId.uuidString.lowercased())/finish", body: Data("{}".utf8))
    }

    func undoImport(_ importId: UUID) async throws {
        _ = try await importRequest("api/v1/imports/\(importId.uuidString.lowercased())/undo", body: Data("{}".utf8))
    }

    func importsOverview() async throws -> ImportsOverview {
        let data = try await importRequest("api/v1/imports", method: "GET")
        return try JSONDecoder().decode(ImportsOverview.self, from: data)
    }

    /// "Looks right" (`confirm`) or "Wrong book, use my details" (`original`).
    func resolveImportCheck(_ entryId: UUID, useOriginal: Bool) async throws {
        let body = try JSONEncoder().encode(["action": useOriginal ? "original" : "confirm"])
        _ = try await importRequest("api/v1/imports/checks/\(entryId.uuidString.lowercased())", body: body)
    }
}
