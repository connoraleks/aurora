import Foundation

extension AuroraAPI {
    /// A reading moment drawn as a picture to share (PNG). The website draws it from the
    /// reader's own data, so it matches the site. Nothing is saved. Throws the website's
    /// message when there's nothing to draw (no streak yet, an empty year).
    func shareCard(_ request: ShareCard.Request, shape: QuoteCard.Shape, look: QuoteCard.Look) async throws -> Data {
        var body: [String: Any] = request.payload
        // The website wants the year as a number and the name switch as true or false.
        switch request.moment {
        case .year(let year), .yearColor(let year): body["year"] = year
        case .libraryCard(_, let named), .checkoutCard(_, let named), .readingMatch(_, let named): body["named"] = named
        default: break
        }
        if case .month(_, _, let show, let covers) = request.moment {
            body["show"] = show.map(\.rawValue)
            body["covers"] = covers
        }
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

extension AuroraAPI {
    /// The months a monthly wrap can be made for (this month and the eleven before it, newest
    /// first, empty months left out), each with what its numbers would say. Days are counted
    /// in the device's time zone.
    func monthWraps() async throws -> [MonthWrap.Month] {
        struct Reply: Decodable { let months: [MonthWrap.Month] }
        let data = try await webRequest("api/v1/month-wrap", query: [URLQueryItem(name: "tz", value: TimeZone.current.identifier)])
        return try JSONDecoder().decode(Reply.self, from: data).months
    }
}

extension AuroraAPI {
    /// Whether the website can make library cards for Apple Wallet: it needs Apple's certificate.
    func walletCardOffered() async -> Bool {
        (try? await webRequest("api/v1/wallet-card", method: "HEAD")) != nil
    }

    /// The reader's own library card, made and signed now for Apple Wallet (a .pkpass).
    func walletCard() async throws -> Data {
        try await webRequest("api/v1/wallet-card", query: [URLQueryItem(name: "tz", value: TimeZone.current.identifier)])
    }
}
