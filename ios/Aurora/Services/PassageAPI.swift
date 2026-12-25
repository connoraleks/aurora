import Foundation
import Supabase

/// Comments and reactions tied to a spot in a club's book. Who sees what is the database's call
/// (20270325000600_passages.sql). `reached` is how far the page on screen goes, which it counts
/// for a few points past the logged place; nil when the reader is only looking around.
extension AuroraAPI {
    /// The clubs reading this book (or done with it), the ones on it now first.
    func passageClubs(bookId: UUID) async throws -> [BookClubRead] {
        let reads = try await bookClubReads(bookId: bookId)
        return reads.filter { $0.status == "current" } + reads.filter { $0.status == "finished" }
    }

    func clubPassages(clubBookId: UUID, reached: Double? = nil) async throws -> ClubPassages {
        struct Params: Encodable { let p_club_book: UUID; let p_reached: Double? }
        return try await client.rpc("club_passages", params: Params(p_club_book: clubBookId, p_reached: reached)).execute().value
    }

    /// Nil when it's gone, or further on than the reader is.
    func passageThread(_ id: UUID, reached: Double? = nil) async throws -> PassageThread? {
        struct Params: Encodable { let p_passage: UUID; let p_reached: Double? }
        return try await client.rpc("passage_thread", params: Params(p_passage: id, p_reached: reached)).execute().value
    }

    /// Marks a spot with a comment, a reaction or both, and says which passage it is: the club's
    /// own when somebody marked the same one before.
    @discardableResult
    func markPassage(clubBookId: UUID, spot: PassageSpot, reaction: String? = nil, comment: String? = nil) async throws -> UUID {
        struct Params: Encodable {
            let p_club_book: UUID
            let p_kind: String
            let p_quote: String?
            let p_from: Double
            let p_to: Double
            let p_label: String?
            let p_reaction: String?
            let p_comment: String?

            // A nil is sent as null: the function has no default for the words or the label.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_club_book, forKey: .p_club_book)
                try c.encode(p_kind, forKey: .p_kind)
                try c.encode(p_quote, forKey: .p_quote)
                try c.encode(p_from, forKey: .p_from)
                try c.encode(p_to, forKey: .p_to)
                try c.encode(p_label, forKey: .p_label)
                try c.encode(p_reaction, forKey: .p_reaction)
                try c.encode(p_comment, forKey: .p_comment)
            }
            enum CodingKeys: String, CodingKey { case p_club_book, p_kind, p_quote, p_from, p_to, p_label, p_reaction, p_comment }
        }
        let label = spot.label?.trimmingCharacters(in: .whitespacesAndNewlines)
        let id: UUID
        do {
            id = try await client.rpc("mark_passage", params: Params(
                p_club_book: clubBookId, p_kind: spot.kind.rawValue, p_quote: spot.quote,
                p_from: min(spot.from, spot.to), p_to: spot.to,
                p_label: label?.isEmpty == false ? String(label!.prefix(200)) : nil,
                p_reaction: reaction,
                p_comment: comment.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000)) }
            )).execute().value
        } catch {
            throw SocialError.message(DiscussionCopy.postProblem(error, code: (error as? PostgrestError)?.code))
        }
        if comment != nil { UsageStats.discussionPosted(.comment) }
        if reaction != nil { UsageStats.discussionPosted(.reaction) }
        return id
    }

    /// Adds or takes back your emoji on a passage. The database only allows it on ones you can see.
    func setPassageReaction(_ id: UUID, kind: String, on: Bool, reached: Double? = nil) async throws {
        struct Params: Encodable { let p_passage: UUID; let p_kind: String; let p_on: Bool; let p_reached: Double? }
        try await client.rpc("set_passage_reaction", params: Params(p_passage: id, p_kind: kind, p_on: on, p_reached: reached)).execute()
        if on { UsageStats.discussionPosted(.reaction) }
    }
}
