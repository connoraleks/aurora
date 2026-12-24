import Foundation
import Supabase

/// Recommendations, notes that wait at a spot, and buddy reads. Who may read or send what is
/// the database's call (friend_notes RLS, waiting_notes(), the buddy read RPCs); nothing here
/// filters for privacy. Mirrors src/lib/friend-notes.ts and books/friend-note-actions.ts.
extension AuroraAPI {
    private static let noteColumns =
        "id, kind, percent, body, created_at, reached_at, outcome, author:profiles!friend_notes_author_id_fkey(id, username, display_name, avatar_url), recipient:profiles!friend_notes_recipient_id_fkey(id, username, display_name, avatar_url), book:books(id, title, authors, cover_url:shown_cover)"

    private struct BookParam: Encodable { let p_book: UUID? }
    private struct ReadParam: Encodable { let p_id: UUID }

    private func waitingNotes(bookId: UUID?) async -> [WaitingNote] {
        do {
            let rows: [WaitingNote] = try await client.rpc("waiting_notes", params: BookParam(p_book: bookId)).execute().value
            return rows
        } catch {
            return []
        }
    }

    /// What the viewer sent about one book, newest first. The database says what became of a
    /// note ("reached", "in their library") only while that friend's reading is the viewer's
    /// to see. Nil when the answer didn't come.
    private func sentNotes(bookId: UUID) async -> [FriendNote]? {
        do {
            let rows: [FriendNote]? = try await client.rpc("sent_friend_notes", params: BookParam(p_book: bookId)).execute().value
            return rows
        } catch {
            return nil
        }
    }

    /// The viewer's running buddy reads and open invitations, newest first.
    func myBuddyReads() async -> [BuddyRead] {
        do {
            let reads: [BuddyRead]? = try await client.rpc("my_buddy_reads").execute().value
            return reads ?? []
        } catch {
            return []
        }
    }

    /// What friends have sent the viewer about one book, what the viewer sent, and what's
    /// still waiting. Empty before the migration is live.
    func bookFriendNotes(bookId: UUID) async -> BookFriendNotes {
        guard let me = try? await currentUserId() else { return BookFriendNotes() }
        async let rowsTask: [FriendNote] = client
            .from("friend_notes")
            .select(Self.noteColumns)
            .eq("book_id", value: bookId.uuidString)
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
        async let sentTask = sentNotes(bookId: bookId)
        async let waitingTask = waitingNotes(bookId: bookId)
        async let readsTask = myBuddyReads()
        guard let all = try? await rowsTask else { return BookFriendNotes() }
        let sent = await sentTask
        return BookFriendNotes(
            received: all.filter { $0.recipient?.id == me && $0.outcome != "dismissed" },
            // Before the migration is live: the rows the table still hands over.
            sent: sent ?? all.filter { $0.author?.id == me },
            waiting: await waitingTask,
            buddyReads: await readsTask.filter { $0.book.id == bookId }
        )
    }

    /// The Friends tab's cards.
    func friendInbox() async -> FriendInbox {
        guard let me = try? await currentUserId() else { return FriendInbox() }
        async let rowsTask: [FriendNote] = client
            .from("friend_notes")
            .select(Self.noteColumns)
            .eq("recipient_id", value: me.uuidString)
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
        async let waitingTask = waitingNotes(bookId: nil)
        async let readsTask = myBuddyReads()
        guard let all = try? await rowsTask else { return FriendInbox() }
        let split = FriendNoteCopy.inbox(notes: all, me: me)
        return FriendInbox(
            recommendations: Array(split.recommendations.prefix(30)),
            reached: Array(split.reached.prefix(20)),
            waiting: await waitingTask,
            buddyReads: await readsTask
        )
    }

    /// One buddy read, or nil when it isn't the viewer's to see.
    func buddyRead(id: UUID) async -> BuddyRead? {
        do {
            let read: BuddyRead? = try await client.rpc("buddy_read", params: ReadParam(p_id: id)).execute().value
            return read
        } catch {
            return nil
        }
    }

    /// Recommends a book to friends, or leaves them a note at a spot. One row per friend; the
    /// database checks each is a friend (or a buddy in this book) and not blocked. Returns how
    /// many went through and, when some didn't, why.
    func sendFriendNotes(bookId: UUID, to friends: [UUID], kind: FriendNote.Kind, percent: Double?, body: String) async throws -> (sent: Int, problem: String?) {
        struct Row: Encodable {
            let recipient_id: UUID
            let book_id: UUID
            let kind: String
            let percent: Double?
            let body: String?
        }
        let text = String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(FriendNoteRules.noteMax))
        guard !friends.isEmpty else { throw SocialError.message("Pick at least one friend.") }
        if kind == .spot, text.isEmpty { throw SocialError.message("Write the note first.") }
        var sent = 0
        var problem: String?
        for friend in friends {
            let row = Row(
                recipient_id: friend,
                book_id: bookId,
                kind: kind.rawValue,
                percent: kind == .spot ? min(100, max(0, percent ?? 0)) : nil,
                body: text.isEmpty ? nil : text
            )
            do {
                try await client.from("friend_notes").insert(row, returning: .minimal).execute()
                sent += 1
            } catch {
                if problem == nil { problem = FriendNoteCopy.error(String(describing: error)) }
            }
        }
        if sent == 0 { throw SocialError.message(problem ?? FriendNoteCopy.error("")) }
        return (sent, problem)
    }

    /// Takes back a note you sent, or clears one you were sent. The database refuses the rest.
    func deleteFriendNote(_ id: UUID) async throws {
        struct NoteParam: Encodable { let p_note: UUID }
        do {
            // A sender can't read the row of a note to a friend whose shelf is hidden from
            // them, so a plain delete would quietly match nothing.
            try await client.rpc("delete_friend_note", params: NoteParam(p_note: id)).execute()
        } catch {
            // Before the migration is live.
            try await client.from("friend_notes").delete().eq("id", value: id.uuidString).execute()
        }
    }

    /// "Not for me" on a recommendation.
    func dismissRecommendation(_ id: UUID) async throws {
        struct Params: Encodable { let p_note: UUID }
        try await client.rpc("dismiss_recommendation", params: Params(p_note: id)).execute()
    }

    /// Starts a buddy read and invites the friends, optionally between two dates (YYYY-MM-DD).
    /// Returns its id.
    func startBuddyRead(bookId: UUID, friends: [UUID], startsOn: String? = nil, endsOn: String? = nil) async throws -> UUID {
        struct Params: Encodable { let p_book: UUID; let p_friends: [UUID] }
        struct Dated: Encodable { let p_book: UUID; let p_friends: [UUID]; let p_starts_on: String?; let p_ends_on: String? }
        do {
            if startsOn == nil, endsOn == nil {
                return try await client.rpc("start_buddy_read", params: Params(p_book: bookId, p_friends: friends)).execute().value
            }
            return try await client.rpc("start_buddy_read", params: Dated(p_book: bookId, p_friends: friends, p_starts_on: startsOn, p_ends_on: endsOn)).execute().value
        } catch {
            throw SocialError.message(FriendNoteCopy.error(String(describing: error)))
        }
    }

    /// Hosts: sets (or clears, with nils and no weeks) the dates and the weekly schedule.
    func setBuddySchedule(id: UUID, startsOn: String?, endsOn: String?, weeks: [BuddySchedule.Week]) async throws {
        struct Params: Encodable {
            let p_id: UUID
            let p_starts_on: String?
            let p_ends_on: String?
            let p_weeks: [BuddySchedule.Week]

            // Clearing the dates sends them as null: the function has no defaults for them.
            func encode(to encoder: Encoder) throws {
                enum Keys: String, CodingKey { case p_id, p_starts_on, p_ends_on, p_weeks }
                var c = encoder.container(keyedBy: Keys.self)
                try c.encode(p_id, forKey: .p_id)
                try c.encode(p_starts_on, forKey: .p_starts_on)
                try c.encode(p_ends_on, forKey: .p_ends_on)
                try c.encode(p_weeks, forKey: .p_weeks)
            }
        }
        do {
            try await client.rpc("set_buddy_read_schedule", params: Params(p_id: id, p_starts_on: startsOn, p_ends_on: endsOn, p_weeks: weeks)).execute()
        } catch {
            throw SocialError.message(FriendNoteCopy.error(String(describing: error)))
        }
    }

    /// Hosts: makes a reader a co-host, or not.
    func setBuddyCohost(id: UUID, userId: UUID, cohost: Bool) async throws {
        struct Params: Encodable { let p_id: UUID; let p_user: UUID; let p_cohost: Bool }
        do {
            try await client.rpc("set_buddy_cohost", params: Params(p_id: id, p_user: userId, p_cohost: cohost)).execute()
        } catch {
            throw SocialError.message(FriendNoteCopy.error(String(describing: error)))
        }
    }

    /// Hosts: takes someone out of the buddy read. They can't be invited back.
    func removeFromBuddyRead(id: UUID, userId: UUID) async throws {
        struct Params: Encodable { let p_id: UUID; let p_user: UUID }
        do {
            try await client.rpc("remove_from_buddy_read", params: Params(p_id: id, p_user: userId)).execute()
        } catch {
            throw SocialError.message(FriendNoteCopy.error(String(describing: error)))
        }
    }

    /// What "Split it into weeks" works from: the book's chapters (any format's list) and page count.
    func buddyScheduleSource(bookId: UUID) async -> (chapters: [BuddySchedule.Chapter], pageCount: Int?) {
        struct Row: Decodable { let page_count: Int? }
        async let listsTask = try? chapterLists(bookId: bookId)
        async let rowTask: [Row]? = try? client.from("books").select("page_count").eq("id", value: bookId.uuidString).limit(1).execute().value
        let chapters = (await listsTask).map { Chapters.merge($0.lists) } ?? []
        let pages = (await rowTask)?.first?.page_count
        return (chapters.map { .init(title: $0.title, endPercent: $0.endPercent) }, pages.flatMap { $0 > 0 ? $0 : nil })
    }

    func inviteToBuddyRead(id: UUID, friends: [UUID]) async throws {
        struct Params: Encodable { let p_id: UUID; let p_friends: [UUID] }
        do {
            try await client.rpc("invite_to_buddy_read", params: Params(p_id: id, p_friends: friends)).execute()
        } catch {
            throw SocialError.message(FriendNoteCopy.error(String(describing: error)))
        }
    }

    func answerBuddyRead(id: UUID, join: Bool) async throws {
        struct Params: Encodable { let p_id: UUID; let p_join: Bool }
        do {
            try await client.rpc("answer_buddy_read", params: Params(p_id: id, p_join: join)).execute()
        } catch {
            throw SocialError.message(FriendNoteCopy.error(String(describing: error)))
        }
    }

    func leaveBuddyRead(id: UUID) async throws {
        do {
            try await client.rpc("leave_buddy_read", params: ReadParam(p_id: id)).execute()
        } catch {
            throw SocialError.message(FriendNoteCopy.error(String(describing: error)))
        }
    }
}
