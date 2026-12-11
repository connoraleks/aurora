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

/// Book covers: choosing another edition's cover, and fixing wrong-edition covers.
extension AuroraAPI {
    /// Every edition's cover for a book, best first, in the phone's language.
    func coverOptions(bookId: UUID) async throws -> [CoverOption] {
        struct Response: Decodable { let options: [CoverOption] }
        let data = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/covers")
        return try JSONDecoder().decode(Response.self, from: data).options
    }

    /// Uses that cover for the book (everyone sees it).
    func chooseCover(bookId: UUID, coverUrl: String) async throws {
        let body = try JSONEncoder().encode(["coverUrl": coverUrl])
        _ = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/covers", method: "POST", body: body)
    }

    /// Fixes covers on the shelf that haven't been checked yet (a translation's or a
    /// large-print edition's), a batch at a time. Returns how many changed.
    func refreshCovers() async throws -> Int {
        struct Response: Decodable {
            let checked: Int
            let updated: Int
            let batch: Int
        }
        var updated = 0
        for _ in 0 ..< 5 {
            let data = try await webRequest("api/v1/books/refresh-covers", method: "POST")
            let result = try JSONDecoder().decode(Response.self, from: data)
            updated += result.updated
            if result.checked < result.batch { break }
        }
        return updated
    }
}
