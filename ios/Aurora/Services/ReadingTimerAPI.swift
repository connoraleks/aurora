import Foundation
import Supabase

/// The reading timer on the account (`reading_timers`): read it, and start, pause, resume or
/// throw it away through the database's functions, which check the book is yours.
extension AuroraAPI {
    /// Your timer with the book it's timing, or nil (none, or the table isn't deployed yet).
    func readingTimer() async throws -> (timer: ReadingTimer, bookId: UUID, title: String, author: String?)? {
        struct Row: Decodable {
            let user_book_id: UUID
            let started_at: String
            let paused_at: String?
            let paused_seconds: Int
            let user_book: Shelf
            struct Shelf: Decodable { let book_id: UUID; let book: Book }
            struct Book: Decodable { let title: String; let authors: [String]? }
        }
        let rows: [Row] = try await client
            .from("reading_timers")
            .select("user_book_id, started_at, paused_at, paused_seconds, user_book:user_books!inner(book_id, book:books!inner(title, authors))")
            .limit(1)
            .execute()
            .value
        guard let row = rows.first, let started = Self.timestamp(row.started_at) else { return nil }
        let timer = ReadingTimer(
            userBookId: row.user_book_id, startedAt: started, pausedAt: row.paused_at.flatMap(Self.timestamp), pausedSeconds: row.paused_seconds
        )
        return (timer, row.user_book.book_id, row.user_book.book.title, row.user_book.book.authors?.first)
    }

    /// A Postgres timestamp ("2026-12-19T20:00:00.123456+00:00"), to the second.
    static func timestamp(_ text: String) -> Date? {
        let whole = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: whole)
    }

    func startReadingTimer(shelfEntryId: UUID) async throws {
        struct Params: Encodable { let p_user_book: UUID }
        try await client.rpc("start_reading_timer", params: Params(p_user_book: shelfEntryId)).execute()
    }

    func setReadingTimerPaused(_ paused: Bool) async throws {
        try await client.rpc(paused ? "pause_reading_timer" : "resume_reading_timer").execute()
    }

    func discardReadingTimer() async throws {
        let userId = try await currentUserId()
        try await client.from("reading_timers").delete().eq("user_id", value: userId.uuidString).execute()
    }
}
