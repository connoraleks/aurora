import Foundation
import Supabase

/// A book on the reader's Aurora shelf (`user_books` joined with `books`).
struct ShelfEntry: Decodable, Identifiable, Hashable {
    let id: UUID
    let bookId: UUID
    let status: String
    let format: String?
    let progressPercent: Double
    let book: Book

    struct Book: Decodable, Hashable {
        let id: UUID
        let title: String
        let authors: [String]
        let coverUrl: String?
        let isbn13: String?

        enum CodingKeys: String, CodingKey {
            case id, title, authors
            case coverUrl = "cover_url"
            case isbn13
        }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case bookId = "book_id"
        case status, format
        case progressPercent = "progress_percent"
        case book
    }
}

/// Talks to Aurora's Supabase backend as the signed-in reader. Every query runs under
/// the same row-level security as the web app, so the app can't see or change anything
/// the website couldn't.
///
/// Ground rule: only metadata and positions go to the server. Book files stay on the device.
struct AuroraAPI {
    let client: SupabaseClient

    private static let shelfColumns =
        "id, book_id, status, format, progress_percent, book:books(id, title, authors, cover_url, isbn13)"

    func currentUserId() async throws -> UUID {
        try await client.auth.session.user.id
    }

    /// The reader's whole shelf, most recently touched first.
    func shelf() async throws -> [ShelfEntry] {
        let userId = try await currentUserId()
        return try await client
            .from("user_books")
            .select(Self.shelfColumns)
            .eq("user_id", value: userId.uuidString)
            .order("updated_at", ascending: false)
            .execute()
            .value
    }

    /// Finds or creates the catalog row for a book (de-duplicated by ISBN server-side).
    func upsertBook(title: String, authors: [String], isbn13: String?) async throws -> UUID {
        struct Params: Encodable {
            let p_title: String
            let p_authors: [String]
            let p_isbn13: String?
        }
        return try await client
            .rpc("upsert_book", params: Params(p_title: title, p_authors: authors, p_isbn13: isbn13))
            .execute()
            .value
    }

    /// The reader's shelf entry for a book, creating it (as an in-app ebook read) if needed.
    func ensureShelfEntry(bookId: UUID) async throws -> ShelfEntry {
        let userId = try await currentUserId()
        let existing: [ShelfEntry] = try await client
            .from("user_books")
            .select(Self.shelfColumns)
            .eq("user_id", value: userId.uuidString)
            .eq("book_id", value: bookId.uuidString)
            .limit(1)
            .execute()
            .value
        if let entry = existing.first { return entry }

        struct NewEntry: Encodable {
            let book_id: UUID
            let status: String
            let format: String
            let source: String
        }
        return try await client
            .from("user_books")
            .insert(NewEntry(book_id: bookId, status: "reading", format: "ebook", source: "in_app"))
            .select(Self.shelfColumns)
            .single()
            .execute()
            .value
    }

    /// Appends a progress event. The database moves the shelf position (and so the
    /// reader's spoiler gate) to match.
    func logProgress(shelfEntryId: UUID, percent: Double, chapter: String?) async throws {
        struct Event: Encodable {
            let user_book_id: UUID
            let format: String
            let percent: Double
            let chapter_label: String?
            let source: String
        }
        let label = chapter.map { String($0.prefix(200)) }
        try await client
            .from("progress_events")
            .insert(Event(user_book_id: shelfEntryId, format: "ebook", percent: percent, chapter_label: label, source: "in_app"))
            .execute()
    }
}
