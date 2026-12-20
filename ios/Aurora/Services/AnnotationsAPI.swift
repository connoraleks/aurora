import Foundation
import Supabase

/// Reader marks on the account (the annotations table): what `AnnotationSync` sends and
/// fetches, and "Your highlights" on a book's page. Row level security keeps every call to
/// the signed-in reader's own marks; nothing here filters.
extension AuroraAPI {
    /// The reader's marks the account took after `since` (a `synced_at` from an earlier
    /// answer), oldest first, removed ones included. For the next page of the same round,
    /// pass the last row's `synced_at` and id.
    func annotationsSince(_ since: String?, after: UUID?, limit: Int = 500) async throws -> [RemoteAnnotation] {
        struct Params: Encodable {
            let p_since: String?
            let p_after: UUID?
            let p_limit: Int
        }
        return try await client
            .rpc("annotations_since", params: Params(p_since: since, p_after: after, p_limit: limit))
            .execute()
            .value
    }

    /// Sends marks added or changed here. The account keeps whichever change is latest.
    func pushAnnotations(_ rows: [AnnotationRow]) async throws {
        guard !rows.isEmpty else { return }
        try await client.from("annotations").upsert(rows, onConflict: "id", returning: .minimal).execute()
    }

    /// Tells the account these marks were removed at `at`. A mark changed later on another
    /// device stays.
    func removeAnnotations(ids: [UUID], at: Date) async throws {
        guard !ids.isEmpty else { return }
        struct Patch: Encodable {
            let deleted_at: String
            let updated_at: String
        }
        let time = AnnotationTime.string(at)
        try await client
            .from("annotations")
            .update(Patch(deleted_at: time, updated_at: time), returning: .minimal)
            .in("id", values: ids.map(\.uuidString))
            .execute()
    }

    /// Says which catalog book a book file's marks belong to, so its page lists them.
    func linkAnnotations(bookKey: String, bookId: UUID) async throws {
        struct Patch: Encodable { let book_id: UUID }
        try await client
            .from("annotations")
            .update(Patch(book_id: bookId), returning: .minimal)
            .eq("book_key", value: bookKey)
            .execute()
    }

    /// "Your highlights" on a book's page: the reader's own, from any edition, in book order.
    func bookMarks(bookId: UUID) async throws -> [BookMark] {
        struct Params: Encodable { let p_book: UUID }
        return try await client.rpc("my_book_marks", params: Params(p_book: bookId)).execute().value
    }

    /// Adds, changes or clears the note on one of the reader's highlights, from the book's page.
    func saveMarkNote(id: UUID, note: String?) async throws {
        struct Patch: Encodable {
            let note: String?
            let updated_at: String

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(note, forKey: .note)
                try c.encode(updated_at, forKey: .updated_at)
            }

            enum CodingKeys: String, CodingKey { case note, updated_at }
        }
        let at = try await nextMarkChangeTime(id: id)
        try await client.from("annotations").update(Patch(note: note, updated_at: at), returning: .minimal).eq("id", value: id.uuidString).execute()
    }

    /// Removes one of the reader's highlights, from the book's page: here and in the reader
    /// on every device.
    func removeMark(id: UUID) async throws {
        struct Patch: Encodable {
            let deleted_at: String
            let updated_at: String
        }
        let at = try await nextMarkChangeTime(id: id)
        try await client.from("annotations").update(Patch(deleted_at: at, updated_at: at), returning: .minimal).eq("id", value: id.uuidString).execute()
    }

    /// The time a change to this mark should carry so that it wins over the last one.
    private func nextMarkChangeTime(id: UUID) async throws -> String {
        struct Row: Decodable { let updated_at: String }
        let rows: [Row] = try await client
            .from("annotations")
            .select("updated_at")
            .eq("id", value: id.uuidString)
            .is("deleted_at", value: nil)
            .limit(1)
            .execute()
            .value
        guard let row = rows.first else { throw SocialError.message("That highlight is gone.") }
        return BookMarksCopy.nextChangeTime(after: row.updated_at)
    }
}
