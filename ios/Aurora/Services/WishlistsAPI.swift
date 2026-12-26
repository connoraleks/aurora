import Foundation
import Supabase

/// A member who has brought a wishlist to a club. `collectionId` nil = their Want to read list.
struct ClubWishlistShare: Decodable, Hashable {
    let userId: UUID
    let collectionId: UUID?

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case collectionId = "collection_id"
    }
}

/// A book on at least two members' wishlists. Editions are matched in the database
/// (Open Library work id, then title + author surname); `bookId` is one edition to show.
struct WishlistOverlap: Decodable, Identifiable, Hashable {
    let matchKey: String
    let bookId: UUID
    let title: String
    let authors: [String]
    let coverUrl: String?
    let wantedBy: [UUID]
    let wantedCount: Int
    let inClub: Bool
    let nominated: Bool

    var id: String { matchKey }
    var coverURL: URL? { coverUrl.flatMap(URL.init(string:)) }

    enum CodingKeys: String, CodingKey {
        case matchKey = "match_key"
        case bookId = "book_id"
        case title, authors
        case coverUrl = "cover_url"
        case wantedBy = "wanted_by"
        case wantedCount = "wanted_count"
        case inClub = "in_club"
        case nominated
    }
}

/// What the others in a club want to read: "You might like these" first when something on their
/// lists suits you, then a row for each member whose reading you may see.
struct ClubWishlistPage: Decodable {
    let rows: [SuggestionRow]
    /// Why somebody's list isn't there.
    let note: String?
    /// What bringing your own list shows of it.
    let privacy: String
}

/// Mirrors the website's /clubs/[id]/wishlists (src/app/(app)/clubs/[clubId]/wishlists).
extension AuroraAPI {
    /// Who has brought a list (not what's on it).
    func clubWishlists(clubId: UUID) async throws -> [ClubWishlistShare] {
        try await client.from("club_wishlists").select("user_id, collection_id").eq("club_id", value: clubId.uuidString).execute().value
    }

    func wishlistOverlap(clubId: UUID, limit: Int = 50) async throws -> [WishlistOverlap] {
        struct Params: Encodable {
            let p_club: UUID
            let p_limit: Int
        }
        return try await client.rpc("club_wishlist_overlap", params: Params(p_club: clubId, p_limit: limit)).execute().value
    }

    /// What the club could vote on next: its wishes, yours too, most wanted first.
    func voteBooks(clubId: UUID) async throws -> [WishlistOverlap] {
        struct Params: Encodable { let p_club: UUID }
        return try await client.rpc("club_vote_books", params: Params(p_club: clubId)).execute().value
    }

    /// The website picks the books and words the reasons (src/lib/club-wishlists.ts), so both apps
    /// suggest the same ones.
    func clubWishlistPage(clubId: UUID) async throws -> ClubWishlistPage {
        let data = try await webRequest("api/v1/clubs/\(clubId.uuidString.lowercased())/wishlists")
        return try JSONDecoder().decode(ClubWishlistPage.self, from: data)
    }

    /// "Want to read" on a club's wishlists. It counts on the list you brought there too, when
    /// that's a shelf of your own (same as the website's wantToReadAction).
    func wantToRead(_ s: Suggestion, inClub clubId: UUID) async throws {
        try await wantToRead(s)
        struct Params: Encodable {
            let p_club: UUID
            let p_book: UUID
        }
        try await client.rpc("put_on_club_wishlist", params: Params(p_club: clubId, p_book: try await bookId(for: s))).execute()
    }

    /// Bring (or switch) the list you share with a club: nil = Want to read, or a custom shelf.
    func bringWishlist(clubId: UUID, collectionId: UUID?) async throws {
        let me = try await currentUserId()
        struct Row: Encodable {
            let club_id: UUID
            let user_id: UUID
            let collection_id: UUID?
            // Encode null explicitly so switching back to Want to read sticks.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(club_id, forKey: .club_id)
                try c.encode(user_id, forKey: .user_id)
                try c.encode(collection_id, forKey: .collection_id)
            }
            enum CodingKeys: String, CodingKey { case club_id, user_id, collection_id }
        }
        do {
            try await client.from("club_wishlists")
                .upsert(Row(club_id: clubId, user_id: me, collection_id: collectionId), onConflict: "club_id,user_id", returning: .minimal)
                .execute()
        } catch {
            throw SocialError.message("Couldn't share that list with the club.")
        }
    }

    func stopBringingWishlist(clubId: UUID) async throws {
        let me = try await currentUserId()
        try await client.from("club_wishlists").delete(returning: .minimal)
            .eq("club_id", value: clubId.uuidString).eq("user_id", value: me.uuidString).execute()
    }

    /// A member nominates one overlap with their own nomination.
    func nominateOverlap(roundId: UUID, overlap: WishlistOverlap) async throws {
        struct New: Encodable {
            let round_id: UUID
            let book_id: UUID
            let pitch: String
        }
        do {
            try await client.from("round_nominations")
                .insert(New(round_id: roundId, book_id: overlap.bookId, pitch: "On \(overlap.wantedCount) wishlists"), returning: .minimal)
                .execute()
        } catch let error as PostgrestError {
            throw SocialError.message(
                error.code == "23505" ? "That book is already nominated."
                    : error.message.contains("all your nominations") ? "You've used all your nominations for this round."
                    : "Nominations are closed for this round.")
        }
    }

    /// Admins put the top overlaps up for a vote: into the open round, or a new one.
    func nominateTopOverlaps(clubId: UUID, count: Int) async throws {
        struct Params: Encodable {
            let p_club: UUID
            let p_count: Int
        }
        do {
            try await client.rpc("nominate_wishlist_overlaps", params: Params(p_club: clubId, p_count: count)).execute()
        } catch let error as PostgrestError {
            throw SocialError.message(
                error.message.contains("voting is already open") ? "Voting is already open. Close that round first."
                    : error.message.contains("no overlaps") ? "Every overlap is already nominated or a club book."
                    : "Only club admins can start a vote.")
        }
    }
}
