import Foundation
import Supabase

/// Shelves worth sharing: a shelf's own page, the shelves friends shared in Activity, the
/// cheers and replies on them, the books friends suggest, and copies. Who may open a shelf,
/// answer it, suggest for it or copy it is the database's call (shelf_page, shelf_feed, the
/// tables' rules); nothing here filters for privacy. Mirrors src/lib/shelves.ts and the actions
/// in src/app/(app)/shelves/actions.ts.
extension AuroraAPI {
    /// One shelf's page, for whoever may open it; nil when it is gone or isn't yours to open.
    func shelfPage(_ id: UUID) async throws -> SharedShelf? {
        struct Params: Encodable { let p_shelf: UUID }
        let data = try await client.rpc("shelf_page", params: Params(p_shelf: id)).execute().data
        return SharedShelf.decode(data)
    }

    /// The shelves friends shared lately, newest first, each with its first covers.
    func shelfFeed(friendIds: [UUID], limit: Int = 20) async throws -> [SharedShelf] {
        guard !friendIds.isEmpty else { return [] }
        struct Params: Encodable { let p_users: [UUID]; let p_days: Int; let p_limit: Int }
        let data = try await client.rpc("shelf_feed", params: Params(p_users: friendIds, p_days: 14, p_limit: limit)).execute().data
        return SharedShelf.decodeList(data)
    }

    /// Gives (or takes back) a cheer on a shelf a friend shared. The database decides whose you can cheer.
    func setShelfCheer(_ cheer: Cheer, on shelfId: UUID, given: Bool) async throws {
        if given {
            struct New: Encodable { let collection_id: UUID; let emoji: String }
            do {
                try await client.from("cheers").insert(New(collection_id: shelfId, emoji: cheer.rawValue)).execute()
            } catch let error as PostgrestError where error.code == "23505" {
                // Already cheered (double tap).
            }
        } else {
            let me = try await currentUserId()
            try await client
                .from("cheers")
                .delete()
                .eq("collection_id", value: shelfId.uuidString)
                .eq("emoji", value: cheer.rawValue)
                .eq("from_user", value: me.uuidString)
                .execute()
        }
    }

    // MARK: Your own shelf

    /// Who can see one of your shelves.
    func setShelfVisibility(_ id: UUID, to visibility: SharedShelf.Visibility) async throws {
        struct Update: Encodable { let visibility: String }
        struct Saved: Decodable { let id: UUID }
        let saved: [Saved] = try await client
            .from("collections")
            .update(Update(visibility: visibility.rawValue))
            .eq("id", value: id.uuidString)
            .select("id")
            .execute()
            .value
        if saved.isEmpty { throw SocialError.message("Couldn't save that. Try again.") }
    }

    /// Whether a shelf's books are numbered, in the order you put them.
    func setShelfNumbered(_ id: UUID, to numbered: Bool) async throws {
        struct Update: Encodable { let numbered: Bool }
        struct Saved: Decodable { let id: UUID }
        let saved: [Saved] = try await client
            .from("collections")
            .update(Update(numbered: numbered))
            .eq("id", value: id.uuidString)
            .select("id")
            .execute()
            .value
        if saved.isEmpty { throw SocialError.message("Couldn't save that. Try again.") }
    }

    /// "Share with friends": posts the shelf to Friends' Activity, once. The database stamps when.
    func shareShelf(_ id: UUID) async throws {
        struct Update: Encodable { let shared_at: String }
        struct Saved: Decodable { let id: UUID }
        do {
            let saved: [Saved] = try await client
                .from("collections")
                .update(Update(shared_at: Timestamp.string(Date())))
                .eq("id", value: id.uuidString)
                .select("id")
                .execute()
                .value
            if saved.isEmpty { throw SocialError.message(ShelfWords.shareError(message: nil)) }
        } catch let error as PostgrestError {
            throw SocialError.message(ShelfWords.shareError(message: [error.code, error.message].compactMap { $0 }.joined(separator: " ")))
        }
    }

    /// "Send to one friend": the shelf's link as a message in your conversation with them.
    /// Answers with the conversation, to open it.
    func sendShelf(_ shelf: SharedShelf, toFriend username: String) async throws -> UUID {
        guard shelf.viewer == .owner, shelf.visibility != .private else {
            throw SocialError.message("A shelf only you can see can't be sent.")
        }
        guard let conversation = try await openConversation(username: username) else {
            throw SocialError.message("You can only message friends.")
        }
        do {
            try await sendMessage(ShelfWords.message(name: shelf.name, url: ShelfWords.url(shelf.id).absoluteString),
                                  to: conversation, clientId: UUID(), replyTo: nil, about: nil)
        } catch is PostgrestError {
            throw SocialError.message("Couldn't send it. They may have messages turned off.")
        }
        return conversation
    }

    /// Your note on one book of your shelf; empty takes it off.
    func setShelfNote(shelfId: UUID, entryId: UUID, note: String) async throws {
        struct Update: Encodable {
            let note: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(note, forKey: .note) // explicit null clears it
            }
            enum CodingKeys: String, CodingKey { case note }
        }
        struct Saved: Decodable { let user_book_id: UUID }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= ShelfWords.noteMax else {
            throw SocialError.message("Keep the note under \(ShelfWords.noteMax) characters.")
        }
        let saved: [Saved] = try await client
            .from("collection_books")
            .update(Update(note: text.isEmpty ? nil : text))
            .eq("collection_id", value: shelfId.uuidString)
            .eq("user_book_id", value: entryId.uuidString)
            .select("user_book_id")
            .execute()
            .value
        if saved.isEmpty { throw SocialError.message("Couldn't save the note. Try again.") }
    }

    /// The owner's answer to a suggestion: "Add to shelf" or "Not this one".
    func decideShelfSuggestion(_ id: UUID, add: Bool) async throws {
        struct Params: Encodable { let p_suggestion: UUID; let p_add: Bool }
        do {
            try await client.rpc("decide_shelf_suggestion", params: Params(p_suggestion: id, p_add: add)).execute()
        } catch is PostgrestError {
            throw SocialError.message("Couldn't save that. Try again.")
        }
    }

    // MARK: A friend's shelf

    /// Answers a friend's shelf (or, under your own, your friends). The database checks you may.
    func postShelfReply(shelfId: UUID, body: String) async throws {
        struct Row: Encodable { let collection_id: UUID; let body: String }
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SocialError.message("Write a reply first.") }
        guard text.count <= ShelfWords.replyMax else {
            throw SocialError.message(ShelfWords.replyError(message: "shelf_replies_body_length"))
        }
        do {
            try await client.from("shelf_replies").insert(Row(collection_id: shelfId, body: text), returning: .minimal).execute()
        } catch let error as PostgrestError {
            // The database's refusals in words; a lost connection says so itself (ErrorText).
            throw SocialError.message(ShelfWords.replyError(message: [error.code, error.message].compactMap { $0 }.joined(separator: " ")))
        }
    }

    /// Takes down a reply: your own, or any reply under your shelf. The database refuses the
    /// rest, which comes back as nothing deleted.
    func deleteShelfReply(_ id: UUID) async throws {
        struct Gone: Decodable { let id: UUID }
        let gone: [Gone] = try await client.from("shelf_replies").delete().eq("id", value: id.uuidString).select("id").execute().value
        if gone.isEmpty { throw SocialError.message("Couldn't remove that reply. Try again.") }
    }

    /// "Suggest a book" for a friend's shelf: a search result, with an optional reason. Its
    /// owner decides whether it goes on.
    func suggestShelfBook(shelfId: UUID, candidate: BookCandidate, note: String, ownerName: String) async throws {
        struct Row: Encodable {
            let collection_id: UUID
            let book_id: UUID
            let note: String?
        }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= ShelfWords.noteMax else {
            throw SocialError.message("Keep the reason under \(ShelfWords.noteMax) characters.")
        }
        let bookId = try await upsertBook(candidate)
        do {
            try await client
                .from("shelf_suggestions")
                .insert(Row(collection_id: shelfId, book_id: bookId, note: text.isEmpty ? nil : text), returning: .minimal)
                .execute()
        } catch let error as PostgrestError {
            throw SocialError.message(ShelfWords.suggestionError(message: [error.code, error.message].compactMap { $0 }.joined(separator: " "),
                                                                 ownerFirstName: Words.firstName(ownerName)))
        }
    }

    /// Takes back a suggestion its owner hasn't answered yet.
    func withdrawShelfSuggestion(_ id: UUID) async throws {
        struct Gone: Decodable { let id: UUID }
        let gone: [Gone] = try await client.from("shelf_suggestions").delete().eq("id", value: id.uuidString).select("id").execute().value
        if gone.isEmpty { throw SocialError.message("Couldn't take it back. It may have been answered already.") }
    }

    /// "Add 4 to Want to read": the shelf's books you don't have go on your list. Answers with
    /// how many did.
    func addShelfToList(_ id: UUID) async throws -> Int {
        struct Params: Encodable { let p_shelf: UUID }
        do {
            return try await client.rpc("add_shelf_to_list", params: Params(p_shelf: id)).execute().value
        } catch is PostgrestError {
            throw SocialError.message("Couldn't add them. Try again.")
        }
    }

    /// "Save a copy": a shelf of your own with the same books in the same order. Answers with
    /// the copy's id.
    func saveShelfCopy(_ id: UUID) async throws -> UUID {
        struct Params: Encodable { let p_shelf: UUID }
        do {
            return try await client.rpc("save_shelf_copy", params: Params(p_shelf: id)).execute().value
        } catch let error as PostgrestError {
            throw SocialError.message(ShelfWords.copyError(message: [error.code, error.message].compactMap { $0 }.joined(separator: " ")))
        }
    }
}
