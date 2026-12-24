import Foundation

/// An author as the website's author search knows them (Open Library behind it).
struct AuthorSummary: Codable, Hashable {
    let name: String
    let openLibraryKey: String?
    /// "1835–1910", or "1975–" for someone living.
    let years: String?
    /// The book most people know them for.
    let topWork: String?
    let photoUrl: String?
}

/// Opens an author's page. A name is enough (from a book's page); Search also passes what it
/// already knows, so the page has its photo and years straight away.
struct AuthorRoute: Hashable, Codable {
    let name: String
    var openLibraryKey: String? = nil
    var years: String? = nil
    var photoUrl: String? = nil
}

extension AuroraAPI {
    private func authorsRequest(_ path: String, query: [URLQueryItem]) async throws -> Data {
        let token = try await client.auth.session.accessToken
        var components = URLComponents(url: AppConfig.webURL.appending(path: path), resolvingAgainstBaseURL: false)!
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Locale.preferredLanguages.prefix(3).joined(separator: ", "), forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    /// Authors whose name fits the words, best first (up to 8).
    func searchAuthors(_ query: String) async throws -> [AuthorSummary] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= SearchMatch.minLookup else { return [] }
        struct Body: Decodable { let results: [AuthorSummary] }
        return try JSONDecoder().decode(Body.self, from: try await authorsRequest("api/v1/authors/search", query: [URLQueryItem(name: "q", value: q)])).results
    }

    /// An author's books, most read first, tagged like book search results.
    func authorBooks(name: String, openLibraryKey: String?) async throws -> (author: AuthorSummary?, books: [BookCandidate]) {
        struct Body: Decodable {
            let author: AuthorSummary?
            let books: [BookCandidate]
        }
        let query = [URLQueryItem(name: "name", value: name)] + (openLibraryKey.map { [URLQueryItem(name: "key", value: $0)] } ?? [])
        let body = try JSONDecoder().decode(Body.self, from: try await authorsRequest("api/v1/authors/books", query: query))
        return (body.author, body.books)
    }
}
