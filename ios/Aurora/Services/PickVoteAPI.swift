import Foundation
import Supabase

/// "Help me pick" (20270318000100_help_me_pick.sql). Friends vote on the website.
extension AuroraAPI {
    /// Your latest vote, open or over; nil when you've never asked. Throws before the migration
    /// is live, and when offline.
    func myPickVote() async throws -> PickVote? {
        try await client.rpc("my_pick_vote").execute().value
    }

    func startPickVote(books: [UUID], hours: Int) async throws -> PickVote {
        struct Params: Encodable { let p_books: [UUID]; let p_hours: Int }
        return try await pickVoteWords {
            try await client.rpc("start_pick_vote", params: Params(p_books: books, p_hours: hours)).execute().value
        }
    }

    /// Ends it now: the link shows how it went.
    func closePickVote(code: String) async throws {
        struct Params: Encodable { let p_code: String }
        try await pickVoteWords { _ = try await client.rpc("close_pick_vote", params: Params(p_code: code)).execute() }
    }

    func deletePickVote(code: String) async throws {
        struct Params: Encodable { let p_code: String }
        try await pickVoteWords { _ = try await client.rpc("delete_pick_vote", params: Params(p_code: code)).execute() }
    }

    /// The database's refusals in the website's words.
    private func pickVoteWords<T>(_ work: () async throws -> T) async throws -> T {
        do {
            return try await work()
        } catch let error as PostgrestError {
            guard let words = PickVote.problem(error.message) else { throw error }
            throw SocialError.message(words)
        }
    }
}
