import Foundation

extension AuroraAPI {
    /// A reading moment drawn as a picture to share (PNG). The website draws it from the
    /// reader's own data, so it matches the site. Nothing is saved. Throws the website's
    /// message when there's nothing to draw (no streak yet, an empty year).
    func shareCard(_ request: ShareCard.Request, shape: QuoteCard.Shape, look: QuoteCard.Look) async throws -> Data {
        var body: [String: Any] = request.payload
        if case .year(let year) = request.moment { body["year"] = year }
        body["shape"] = shape.rawValue
        body["theme"] = look.rawValue
        let token = try await client.auth.session.accessToken
        var urlRequest = URLRequest(url: AppConfig.webURL.appending(path: "api/v1/share-card"))
        urlRequest.httpMethod = "POST"
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let reply: (Data, URLResponse)
        do {
            reply = try await URLSession.shared.data(for: urlRequest)
        } catch {
            throw SocialError.message("The picture couldn't be drawn. Check your connection and try again.")
        }
        let (data, response) = reply
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            struct Reply: Decodable { let message: String? }
            let message = (try? JSONDecoder().decode(Reply.self, from: data))?.message
            throw SocialError.message(message ?? "The picture couldn't be drawn. Try again.")
        }
        return data
    }
}
