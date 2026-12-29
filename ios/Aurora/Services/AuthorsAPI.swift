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
    /// How many of the catalog's readers shelved their books, when Search asked: tells a known
    /// author from a namesake.
    var reads: Int? = nil
}

/// Opens an author's page. A name is enough (from a book's page); Search also passes what it
/// already knows, so the page has its photo and years straight away.
struct AuthorRoute: Hashable, Codable {
    let name: String
    var openLibraryKey: String? = nil
    var years: String? = nil
    var photoUrl: String? = nil

    /// The same page on the website, for sharing (authorHref there).
    func webURL(openLibraryKey key: String?) -> URL {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.!~*'()"))
        var components = URLComponents(url: AppConfig.webURL, resolvingAgainstBaseURL: false)!
        components.percentEncodedPath = "/authors/" + (name.addingPercentEncoding(withAllowedCharacters: safe) ?? "")
        if let key = key ?? openLibraryKey { components.queryItems = [URLQueryItem(name: "key", value: key)] }
        return components.url ?? AppConfig.webURL
    }
}

/// An author's page as the website puts it together (/api/v1/authors/books).
struct AuthorPage: Decodable {
    let author: AuthorSummary?
    let bio: String?
    /// Their books, most read first, tagged like book search results.
    var books: [BookCandidate]
    let friends: Friends?
    /// Whether they're one of the favorites on your page.
    let favorite: Bool?

    /// The friends whose reading you may see.
    struct Friends: Decodable {
        let people: [Friend]
        /// "3 friends read Ann Vale. They rate Salt highest."
        let line: String
    }

    struct Friend: Decodable, Identifiable {
        let id: UUID
        let displayName: String
        let avatarUrl: String?

        enum CodingKeys: String, CodingKey {
            case id
            case displayName = "display_name"
            case avatarUrl = "avatar_url"
        }
    }
}

/// The photos of favorite authors, remembered while the app runs so a profile opened again has
/// them at once.
@MainActor
enum AuthorPortraits {
    enum Answer: Equatable {
        case waiting
        case photo(URL)
        /// The catalog has no photo of them, or isn't answering.
        case noPhoto
    }

    /// By the name asked for.
    private(set) static var known: [String: Answer] = [:]

    /// Asks for the ones not known yet. One the catalog didn't answer about is asked for again next time.
    static func look(for names: [String], api: AuroraAPI) async {
        let missing = names.filter { known[$0] == nil || unanswered.contains($0) }
        guard !missing.isEmpty else { return }
        let found = (try? await api.authorPortraits(missing)) ?? [:]
        guard !Task.isCancelled else { return }
        for name in missing {
            if let address = found[name] {
                unanswered.remove(name)
                known[name] = address.flatMap { URL(string: $0) }.map { .photo($0) } ?? .noPhoto
            } else {
                unanswered.insert(name)
                known[name] = .noPhoto
            }
        }
    }

    private static var unanswered: Set<String> = []
}

extension AuroraAPI {
    /// A photo address for each author, nil when the catalog has none. One it didn't answer about is left out.
    func authorPortraits(_ names: [String]) async throws -> [String: String?] {
        struct Body: Decodable { let portraits: [String: String?] }
        let query = names.map { URLQueryItem(name: "name", value: $0) }
        return try JSONDecoder().decode(Body.self, from: try await webRequest("api/v1/authors/portraits", query: query)).portraits
    }

    /// Authors whose name fits the words, best first (up to 8).
    func searchAuthors(_ query: String) async throws -> [AuthorSummary] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= SearchMatch.minLookup else { return [] }
        struct Body: Decodable { let results: [AuthorSummary] }
        return try JSONDecoder().decode(Body.self, from: try await webRequest("api/v1/authors/search", query: [URLQueryItem(name: "q", value: q)])).results
    }

    /// What the catalog knows of an author, with your friends' reading and your favorite.
    func authorPage(name: String, openLibraryKey: String?) async throws -> AuthorPage {
        // `all`: every book, where the app's older versions get the first few.
        var query = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "all", value: "1")]
        if let openLibraryKey { query.append(URLQueryItem(name: "key", value: openLibraryKey)) }
        return try JSONDecoder().decode(AuthorPage.self, from: try await webRequest("api/v1/authors/books", query: query))
    }

    /// Adds the author to the favorites on your page, or takes them off. Throws the website's
    /// message (the list is full).
    func setFavoriteAuthor(_ name: String, favorite: Bool) async throws {
        struct Body: Encodable {
            let name: String
            let favorite: Bool
        }
        struct Reply: Decodable { let error: String? }
        let token = try await client.auth.session.accessToken
        var request = URLRequest(url: AppConfig.webURL.appending(path: "api/v1/authors/favorite"))
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(Body(name: name, favorite: favorite))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            let reply = try? JSONDecoder().decode(Reply.self, from: data)
            throw SocialError.message(reply?.error ?? "Couldn't save that. Try again.")
        }
    }
}
