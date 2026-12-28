import Foundation
import Supabase

/// Reviews friends can answer: the cards in Friends' Activity and on a book's page, the cheers
/// on them and the replies under them. Who may see a review, answer it or take a reply down is
/// the database's call (review_feed, book_reviews, review_thread, review_replies' rules);
/// nothing here filters for privacy. Mirrors getReviewFeed, getBookReviewCards and
/// getReviewThread in src/lib/data.ts and the actions in friends/actions.ts.
extension AuroraAPI {
    /// The books friends finished, rated or reviewed lately, one card for each friend and book,
    /// newest first. The database leaves out private copies and holds a buddy's review back
    /// until you finish too.
    func reviewFeed(friendIds: [UUID], limit: Int = 20) async throws -> [ReviewCard] {
        guard !friendIds.isEmpty else { return [] }
        struct Params: Encodable { let p_users: [UUID]; let p_days: Int; let p_limit: Int }
        let data = try await client.rpc("review_feed", params: Params(p_users: friendIds, p_days: 14, p_limit: limit)).execute().data
        return ReviewCard.decodeList(data)
    }

    /// What readers you can see made of one book, yours included: the cheers and replies for its page.
    func bookReviewCards(bookId: UUID) async throws -> [ReviewCard] {
        struct Params: Encodable { let p_book: UUID; let p_limit: Int }
        let data = try await client.rpc("book_reviews", params: Params(p_book: bookId, p_limit: 30)).execute().data
        return ReviewCard.decodeList(data)
    }

    /// One review with every reply under it, oldest first; nil when it is gone or isn't yours to see.
    func reviewThread(_ copyId: UUID) async throws -> ReviewThread? {
        struct Params: Encodable { let p_user_book: UUID }
        let data = try await client.rpc("review_thread", params: Params(p_user_book: copyId)).execute().data
        return ReviewThread.decode(data)
    }

    /// Gives (or takes back) a cheer on a book someone finished, rated or reviewed. The database
    /// decides whose you can cheer.
    func setReviewCheer(_ cheer: Cheer, on copyId: UUID, given: Bool) async throws {
        if given {
            struct New: Encodable { let user_book_id: UUID; let emoji: String }
            do {
                try await client.from("cheers").insert(New(user_book_id: copyId, emoji: cheer.rawValue)).execute()
            } catch let error as PostgrestError where error.code == "23505" {
                // Already cheered (double tap).
            }
        } else {
            // A cheer on a finished book may sit on the finish itself: both go.
            struct Params: Encodable { let p_user_book: UUID; let p_emoji: String }
            try await client.rpc("uncheer_review", params: Params(p_user_book: copyId, p_emoji: cheer.rawValue)).execute()
        }
    }

    /// Answers a review (or, under your own, your friends). The database checks you may see it.
    func postReviewReply(copyId: UUID, body: String) async throws {
        struct Row: Encodable { let user_book_id: UUID; let body: String }
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SocialError.message("Write a reply first.") }
        guard text.count <= ReviewAnswers.replyMax else {
            throw SocialError.message("Replies can be \(ReviewAnswers.replyMax) characters at most.")
        }
        do {
            try await client.from("review_replies").insert(Row(user_book_id: copyId, body: text), returning: .minimal).execute()
        } catch let error as PostgrestError {
            // The database's refusals in words; a lost connection says so itself (ErrorText).
            throw SocialError.message(ReviewAnswers.replyError(message: [error.code, error.message].compactMap { $0 }.joined(separator: " ")))
        }
    }

    /// Takes down a reply: your own, or any reply under your review. The database refuses the
    /// rest, which comes back as nothing deleted.
    func deleteReviewReply(_ id: UUID) async throws {
        struct Gone: Decodable { let id: UUID }
        let gone: [Gone] = try await client.from("review_replies").delete().eq("id", value: id.uuidString).select("id").execute().value
        if gone.isEmpty { throw SocialError.message("Couldn't remove that reply. Try again.") }
    }
}
