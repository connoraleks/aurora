import Foundation
import Supabase

/// The reader's exact place in each ebook and comic file (the reading_places table), sent and
/// fetched by `PlaceSync`. Row level security keeps every call to the reader's own.
extension AuroraAPI {
    private static let placeColumns = "book_key, chapter_index, char_offset, href, page, percent, updated_at, synced_at"

    /// Places the account took after `since` (a `synced_at` from an earlier answer), oldest
    /// first; the newest thousand when nothing has been asked yet.
    func readingPlaces(since: String?) async throws -> [PlaceRow] {
        let query = client.from("reading_places").select(Self.placeColumns)
        if let since {
            return try await query.gt("synced_at", value: since).order("synced_at").limit(1000).execute().value
        }
        let rows: [PlaceRow] = try await query.order("synced_at", ascending: false).limit(1000).execute().value
        return rows.reversed()
    }

    /// The place in one book file, as the account has it now.
    func readingPlace(bookKey: String) async throws -> PlaceRow? {
        let rows: [PlaceRow] = try await client.from("reading_places").select(Self.placeColumns)
            .eq("book_key", value: bookKey).limit(1).execute().value
        return rows.first
    }

    /// Sends places. The account keeps whichever was read last.
    func saveReadingPlaces(_ rows: [PlaceRow]) async throws {
        guard !rows.isEmpty else { return }
        try await client.from("reading_places").upsert(rows, onConflict: "user_id,book_key", returning: .minimal).execute()
    }
}
