import Foundation

extension AuroraAPI {
    /// The ways to give a friend a book on their want-to-read list. The website refuses anyone
    /// who isn't a friend and any book it wouldn't show you on their bookcase. Asked for only on
    /// the US App Store, where links to shops may show (see `CopyStorefront`).
    func bookGift(bookId: UUID, to username: String) async throws -> BookGift {
        struct Response: Decodable { let gift: BookGift }
        let data = try await webRequest(
            "api/v1/books/\(bookId.uuidString.lowercased())/gift",
            query: [URLQueryItem(name: "to", value: username), URLQueryItem(name: "storefront", value: "USA")]
        )
        return try JSONDecoder().decode(Response.self, from: data).gift
    }
}
