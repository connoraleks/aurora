import Foundation
import Supabase

/// "Sam saved 2 quotes from Dune" in the friends feed.
struct QuoteFeedItem: Identifiable {
    /// The newest of that day's quotes.
    let id: UUID
    let createdAt: String
    let count: Int
    let user: Person
    let book: BookSummary
}

/// Saved quotes: reading them for a book's page and a profile, and saving, changing,
/// pinning and deleting your own. Who sees which quote is the database's call
/// (quotes_select, book_quotes(), reader_quotes()); nothing here filters.
extension AuroraAPI {
    private static let quoteColumns = "id, user_id, book_id, body, note, percent, place_label, visibility, pinned_at, source, created_at"

    /// A book's quotes: yours first, then friends' and clubmates' that you have read as far as.
    func bookQuotes(bookId: UUID) async throws -> BookQuotes {
        struct Params: Encodable { let p_book: UUID }
        return try await client.rpc("book_quotes", params: Params(p_book: bookId)).execute().value
    }

    /// Someone's quotes for their profile: pinned favourites first, then the newest.
    func readerQuotes(userId: UUID, limit: Int = 12) async throws -> ReaderQuotes {
        struct Params: Encodable { let p_user: UUID; let p_limit: Int }
        return try await client.rpc("reader_quotes", params: Params(p_user: userId, p_limit: limit)).execute().value
    }

    /// Quotes friends saved in the last two weeks, one row per friend, book and day. Only who,
    /// when and which book are read, never the passage. The quotes policy decides which count:
    /// "Only me" quotes never do, nor do quotes further on than the reader has got in that book.
    func quoteFeed(friendIds: [UUID], limit: Int = 20) async throws -> [QuoteFeedItem] {
        guard !friendIds.isEmpty else { return [] }
        struct Row: Decodable {
            let id: UUID
            let created_at: String
            let user: Person?
            let book: BookSummary?
        }
        let since = Timestamp.string(Date().addingTimeInterval(-14 * 86_400))
        let rows: [Row] = try await client
            .from("quotes")
            .select("id, created_at, user:profiles!quotes_user_id_fkey(id, username, display_name, avatar_url), book:shown_book(id, title, authors, cover_url)")
            .in("user_id", values: friendIds.map(\.uuidString))
            .eq("visibility", value: "shelf")
            .gte("created_at", value: since)
            .order("created_at", ascending: false)
            .limit(200)
            .execute()
            .value
        let saves = rows.map { FriendFeed.QuoteSave(createdAt: $0.created_at, userId: $0.user?.id, bookId: $0.book?.id) }
        return FriendFeed.collapseQuotes(saves, limit: limit).compactMap { kept in
            let row = rows[kept.index]
            guard let user = row.user, let book = row.book else { return nil }
            return QuoteFeedItem(id: row.id, createdAt: row.created_at, count: kept.count, user: user, book: book)
        }
    }

    /// Your own quotes from one book, in reading order, for the reader's list.
    func myQuotes(bookId: UUID) async throws -> [SavedQuote] {
        let me = try await currentUserId()
        return try await client
            .from("quotes")
            .select(Self.quoteColumns)
            .eq("book_id", value: bookId.uuidString)
            .eq("user_id", value: me.uuidString)
            .order("percent", ascending: true, nullsFirst: false)
            .order("created_at")
            .execute()
            .value
    }

    /// Saves a new quote, or the changes to one of yours. The passage is tidied first.
    @discardableResult
    func saveQuote(_ draft: QuoteDraft) async throws -> SavedQuote {
        struct Fields: Encodable {
            var book_id: UUID?
            var source: String?
            let body: String
            let note: String?
            let percent: Double?
            let place_label: String?
            let visibility: String

            enum CodingKeys: String, CodingKey { case book_id, source, body, note, percent, place_label, visibility }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                // Only a new quote says which book and where it came from; neither can change.
                try c.encodeIfPresent(book_id, forKey: .book_id)
                try c.encodeIfPresent(source, forKey: .source)
                try c.encode(body, forKey: .body)
                // Explicit nulls, so clearing a note or a place is saved.
                try c.encode(note, forKey: .note)
                try c.encode(percent, forKey: .percent)
                try c.encode(place_label, forKey: .place_label)
                try c.encode(visibility, forKey: .visibility)
            }
        }
        let body = QuoteCopy.clean(draft.body)
        if let problem = QuoteCopy.problem(body: body, percent: draft.percent, onlyMe: draft.onlyMe) {
            throw SocialError.message(problem)
        }
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = draft.placeLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var fields = Fields(
            body: body,
            note: note.isEmpty ? nil : String(note.prefix(QuoteCopy.noteMax)),
            percent: draft.percent.map(Chapters.clamp),
            place_label: label.isEmpty ? nil : String(label.prefix(QuoteCopy.placeLabelMax)),
            visibility: draft.onlyMe ? "private" : "shelf"
        )
        do {
            let rows: [SavedQuote]
            if let id = draft.quoteId {
                rows = try await client
                    .from("quotes")
                    .update(fields)
                    .eq("id", value: id.uuidString)
                    .select(Self.quoteColumns)
                    .execute()
                    .value
            } else {
                fields.book_id = draft.bookId
                fields.source = draft.source
                rows = try await client
                    .from("quotes")
                    .insert(fields)
                    .select(Self.quoteColumns)
                    .execute()
                    .value
            }
            guard let saved = rows.first else { throw SocialError.message("That quote is gone. It may have been deleted on another device.") }
            return saved
        } catch let error as PostgrestError where error.code == "23514" {
            // The 100-a-book limit says so in words; anything else is a rule the form already checks.
            throw SocialError.message(error.message.contains("quotes at most") ? error.message : "That quote couldn't be saved. Check its length and where it is in the book.")
        }
    }

    func deleteQuote(id: UUID) async throws {
        try await client.from("quotes").delete().eq("id", value: id.uuidString).execute()
    }

    /// Pins a quote to the top of your profile, or takes it down. Three can be pinned.
    func pinQuote(id: UUID, pinned: Bool) async throws {
        struct Update: Encodable {
            let pinned_at: String?
            enum CodingKeys: String, CodingKey { case pinned_at }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(pinned_at, forKey: .pinned_at) // explicit null unpins
            }
        }
        do {
            try await client
                .from("quotes")
                .update(Update(pinned_at: pinned ? Timestamp.string(Date()) : nil), returning: .minimal)
                .eq("id", value: id.uuidString)
                .execute()
        } catch let error as PostgrestError where error.code == "23514" {
            throw SocialError.message("Three quotes can be pinned. Unpin one first.")
        }
    }

    /// The quote drawn as a picture to share (PNG). The website draws it, so the card looks
    /// the same from the app and the site. Nothing is saved.
    func quoteCard(_ request: QuoteCard.Request, shape: QuoteCard.Shape, look: QuoteCard.Look) async throws -> Data {
        struct Body: Encodable {
            let body: String
            let title: String
            let author: String?
            let coverUrl: String?
            let shape: String
            let theme: String
        }
        let body = QuoteCopy.clean(request.body)
        if let problem = QuoteCard.problem(body: body, shape: shape) { throw SocialError.message(problem) }
        let payload = try JSONEncoder().encode(Body(
            body: body, title: request.title, author: request.author, coverUrl: request.coverUrl,
            shape: shape.rawValue, theme: look.rawValue
        ))
        do {
            return try await webRequest("api/v1/quote-card", method: "POST", body: payload)
        } catch {
            throw SocialError.message("The card couldn't be drawn. Check your connection and try again.")
        }
    }
}
