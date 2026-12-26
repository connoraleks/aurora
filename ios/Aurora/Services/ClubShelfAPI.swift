import Foundation
import Supabase

/// A free book on a club's shelf.
struct ClubShelfBook: Decodable, Identifiable {
    struct Book: Decodable {
        let id: UUID
        let title: String
        let authors: [String]
        let coverUrl: String?
        let publishedYear: Int?
        let standardEbooksId: String?
        let librivoxId: String?

        enum CodingKeys: String, CodingKey {
            case id, title, authors
            case coverUrl = "cover_url"
            case publishedYear = "published_year"
            case standardEbooksId = "standard_ebooks_id"
            case librivoxId = "librivox_id"
        }

        var summary: BookSummary { BookSummary(id: id, title: title, authors: authors, coverUrl: coverUrl) }
        var editions: ClubShelf.Editions { ClubShelf.Editions(ebook: standardEbooksId != nil, audiobook: librivoxId != nil) }
        /// The audiobook's page on LibriVox (librivoxPage in src/domain/get-a-copy.ts).
        var librivoxPage: URL? { librivoxId.flatMap { URL(string: "https://librivox.org/\($0)") } }
    }

    let addedBy: UUID?
    let createdAt: String
    let book: Book
    var id: UUID { book.id }

    enum CodingKeys: String, CodingKey {
        case book
        case addedBy = "added_by"
        case createdAt = "created_at"
    }
}

/// A free book as "Add a free book" lists it.
struct FreeBook: Decodable, Identifiable {
    /// The catalog's id, when the book is in it already.
    let bookId: UUID?
    let title: String
    let authors: [String]
    let coverUrl: String?
    let publishedYear: Int?
    let ebook: Bool
    let audiobook: Bool
    let onShelf: Bool
    /// What to send back to add it, when it isn't in the catalog.
    let candidate: BookCandidate?

    var id: String { bookId?.uuidString ?? "\(title)|\(authors.first ?? "")|\(publishedYear ?? 0)" }
    var editions: ClubShelf.Editions { ClubShelf.Editions(ebook: ebook, audiobook: audiobook) }
}

extension AuroraAPI {
    /// The club's free books, newest first.
    func clubShelf(clubId: UUID) async throws -> [ClubShelfBook] {
        try await client
            .from("club_shelf_books")
            .select(Reads.clubShelfColumns)
            .eq("club_id", value: clubId.uuidString)
            .order("created_at", ascending: false)
            .limit(200)
            .execute()
            .value
    }

    /// How many free books a club has, and the last one added, for its row on the club's page.
    func clubShelfLatest(clubId: UUID) async throws -> (count: Int, latest: (title: String, addedBy: UUID?)?) {
        struct Row: Decodable {
            struct Book: Decodable { let title: String }
            let added_by: UUID?
            let book: Book?
        }
        let found: PostgrestResponse<[Row]> = try await client
            .from("club_shelf_books")
            .select(Reads.clubShelfLatestColumns, count: .exact)
            .eq("club_id", value: clubId.uuidString)
            .order("created_at", ascending: false)
            .limit(1)
            .execute()
        let latest = found.value.first.flatMap { row -> (title: String, addedBy: UUID?)? in
            row.book.map { ($0.title, row.added_by) }
        }
        return (found.count ?? found.value.count, latest)
    }

    /// The members' copies of these books, as far as each one's privacy lets you see them.
    func shelfCopies(bookIds: [UUID], userIds: [UUID]) async throws -> [ClubShelf.Copy] {
        guard !bookIds.isEmpty, !userIds.isEmpty else { return [] }
        return try await client
            .from("user_books")
            .select(Reads.clubShelfCopyColumns)
            .in("book_id", values: bookIds.map(\.uuidString))
            .in("user_id", values: userIds.map(\.uuidString))
            .limit(1000)
            .execute()
            .value
    }

    /// Free books that match, or with no words a few classics this club doesn't have yet.
    func freeBooks(clubId: UUID, query: String) async throws -> [FreeBook] {
        struct Reply: Decodable { let results: [FreeBook] }
        let data = try await webRequest("api/v1/books/free", query: [
            URLQueryItem(name: "club", value: clubId.uuidString.lowercased()), URLQueryItem(name: "q", value: query),
        ], failure: "The free libraries aren't answering right now. Try again in a minute.")
        return try JSONDecoder().decode(Reply.self, from: data).results
    }

    /// Puts a free book on the club's shelf. Throws the website's own words when it can't.
    func addToClubShelf(clubId: UUID, book: FreeBook) async throws {
        struct Body: Encodable {
            let bookId: String?
            let candidate: BookCandidate?
        }
        let body = Body(bookId: book.bookId?.uuidString.lowercased(), candidate: book.bookId == nil ? book.candidate : nil)
        _ = try await webRequest("api/v1/clubs/\(clubId.uuidString.lowercased())/shelf", method: "POST", body: JSONEncoder().encode(body),
                                 failure: "That didn't work. Try again in a moment.")
    }

    func removeFromClubShelf(clubId: UUID, bookId: UUID) async throws {
        try await client
            .from("club_shelf_books")
            .delete()
            .eq("club_id", value: clubId.uuidString)
            .eq("book_id", value: bookId.uuidString)
            .execute()
    }
}
