import Foundation

/// An outside or friends' rating on a suggestion: "4.2★ · 1,203 on Open Library".
struct OutsideRating: Decodable, Hashable {
    let average: Double
    let count: Int
    /// "Open Library", "Google Books" or "Book Worms" (friends who rated it).
    let source: String

    var summary: String {
        let n = count.formatted()
        return source == "Book Worms"
            ? "\(String(format: "%.1f", average))★ · \(n) friends"
            : "\(String(format: "%.1f", average))★ · \(n) on \(source)"
    }
}

/// A friend or clubmate who loved a suggested book.
struct SuggestionPerson: Decodable, Hashable {
    let username: String
    let displayName: String
    let avatarUrl: String?
    let rating: Int
}

/// One suggestion on Library → Discover. Mirrors `Suggestion` in src/domain/discovery.ts.
struct Suggestion: Decodable, Identifiable, Hashable {
    /// "ol:OL45804W" or "tx:…": what "Not for me" stores.
    let key: String
    /// The catalog book, when Book Worms already has it.
    let bookId: UUID?
    let candidate: BookCandidate
    /// Why it's here: "Maya rated it 4.5★".
    let reason: String
    let people: [SuggestionPerson]
    let rating: OutsideRating?
    let pages: Int?
    let moods: [String]

    var id: String { key }

    /// "320 pages · dark · tense"
    var detail: String? {
        let parts = [pages.map { "\($0) pages" }].compactMap { $0 } + moods
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// A row of suggestions: "From your people", "Because you loved Piranesi", ...
struct SuggestionRow: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let note: String?
    let items: [Suggestion]

    /// Two "Because you loved" rows share an id, so the title keeps them apart.
    var rowKey: String { "\(id)|\(title)" }
}

/// "What readers say" on a book page. Any source can be missing.
struct BookRatings: Decodable {
    struct BookWorms: Decodable {
        let ratingsCount: Int
        /// Nil until three readers have rated it.
        let average: Double?
        let readers: Int
        let moods: [String]
        let pace: String?
    }

    struct OpenLibrary: Decodable {
        let average: Double
        let count: Int
        let wantToRead: Int?
        let url: String
    }

    struct Google: Decodable {
        let average: Double
        let count: Int
        let url: String?
    }

    let bookWorms: BookWorms?
    let openLibrary: OpenLibrary?
    let google: Google?

    var isEmpty: Bool { bookWorms == nil && openLibrary == nil && google == nil }
}

/// Discover: suggestions from friends, clubs, Open Library, and outside ratings. The website
/// builds the rows (src/lib/discovery.ts) so both apps suggest the same books.
extension AuroraAPI {
    /// The reader's suggestion rows. `quick` is the fast subset Home uses.
    func discover(quick: Bool = false) async throws -> [SuggestionRow] {
        struct Response: Decodable { let rows: [SuggestionRow] }
        let query = quick ? [URLQueryItem(name: "quick", value: "1")] : []
        let data = try await webRequest("api/v1/discover", query: query)
        return try JSONDecoder().decode(Response.self, from: data).rows
    }

    /// Book Worms, Open Library and Google Books ratings for one book.
    func bookRatings(bookId: UUID) async throws -> BookRatings {
        let data = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/ratings")
        return try JSONDecoder().decode(BookRatings.self, from: data)
    }

    /// "Not for me": the suggestion never comes back.
    func dismissSuggestion(_ s: Suggestion) async throws {
        struct Row: Encodable {
            let item_key: String
            let title: String
            let authors: [String]
        }
        try await client.from("discovery_dismissals")
            .upsert(Row(item_key: s.key, title: s.candidate.title, authors: s.candidate.authors),
                    onConflict: "user_id,item_key", returning: .minimal, ignoreDuplicates: true)
            .execute()
    }

    /// The catalog id for a suggestion, adding it to the catalog first if it's new.
    func bookId(for s: Suggestion) async throws -> UUID {
        if let id = s.bookId { return id }
        return try await upsertBook(s.candidate)
    }

    /// "Want to read": puts the suggestion on the reader's shelf.
    func wantToRead(_ s: Suggestion) async throws {
        let id = try await bookId(for: s)
        try await shelve(bookId: id, status: "want_to_read", pages: s.candidate.pageCount ?? s.pages)
    }
}
