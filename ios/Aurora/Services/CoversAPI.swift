import Foundation

/// One edition's cover the reader can choose (from Open Library, via the website).
struct CoverOption: Decodable, Identifiable, Hashable {
    let coverUrl: String
    /// "Penguin · 2024 · Hardcover"
    let label: String
    /// MARC code ("eng", "spa"), when Open Library knows it.
    let language: String?
    let recommended: Bool
    let current: Bool?
    var id: String { coverUrl }

    /// The smaller image, for the grid.
    var thumbnailURL: URL? { URL(string: coverUrl.replacingOccurrences(of: "-L.jpg", with: "-M.jpg")) }
}

/// Book covers: cover art for the reader's own copy, and fixing wrong-edition covers.
extension AuroraAPI {
    /// Every edition's cover for a book, best first, in the phone's language. `custom` is
    /// true when the reader already chose cover art for their copy.
    func coverOptions(bookId: UUID) async throws -> (options: [CoverOption], custom: Bool) {
        struct Response: Decodable {
            let options: [CoverOption]
            let custom: Bool?
        }
        let data = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/covers")
        let response = try JSONDecoder().decode(Response.self, from: data)
        return (response.options, response.custom ?? false)
    }

    /// Cover art for the reader's copy, shown on their shelf, bookcase and in what friends
    /// see them reading. Nil goes back to the book's cover.
    func chooseCover(bookId: UUID, coverUrl: String?) async throws {
        // [String: String?] encodes a nil as null, which clears the pick.
        let body = try JSONEncoder().encode(["coverUrl": coverUrl] as [String: String?])
        _ = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/covers", method: "POST", body: body)
    }

    /// A club's cover art for its book (owner and admins; the server checks). Nil follows
    /// the owner's cover art again.
    func chooseClubCover(clubBookId: UUID, coverUrl: String?) async throws {
        struct Params: Encodable {
            let p_club_book: UUID
            let p_cover_url: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_club_book, forKey: .p_club_book)
                try c.encode(p_cover_url, forKey: .p_cover_url) // null, not missing
            }
            enum CodingKeys: String, CodingKey { case p_club_book, p_cover_url }
        }
        try await client.rpc("set_club_book_cover", params: Params(p_club_book: clubBookId, p_cover_url: coverUrl)).execute()
    }

    /// Fixes covers on the shelf that haven't been checked yet (a translation's or a
    /// large-print edition's), a batch at a time. Returns how many changed.
    func refreshCovers() async throws -> Int {
        struct Response: Decodable {
            let checked: Int
            let updated: Int
            let batch: Int
            /// True while unchecked books remain (newer servers).
            let more: Bool?
        }
        var updated = 0
        for _ in 0 ..< 12 {
            let data = try await webRequest("api/v1/books/refresh-covers", method: "POST")
            let result = try JSONDecoder().decode(Response.self, from: data)
            updated += result.updated
            if let more = result.more { if !more || result.checked == 0 { break } } else if result.checked < result.batch { break }
        }
        return updated
    }
}
