import Foundation

/// Listening can be switched off for everyone without a new version of the app: the website
/// says so in api/v1/app-version (`"features": { "listening": false }`), and the reader falls
/// back to Follow along. The last answer is remembered; a phone that never got one listens.
@MainActor
enum ListeningSwitch {
    private static let key = "readAlong.listeningIsOn"
    private static var checkedAt: Date?

    static var isOn: Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: key) == nil || defaults.bool(forKey: key)
    }

    /// Asks the website, at most once a minute, and returns what holds now. Offline, or when it
    /// doesn't say, that's the last answer.
    static func refresh() async -> Bool {
        if let checkedAt, Date().timeIntervalSince(checkedAt) < 60 { return isOn }
        checkedAt = Date()
        var request = URLRequest(url: AppConfig.webURL.appending(path: "api/v1/app-version"))
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            checkedAt = nil
            return isOn
        }
        if let answer = answer(in: data) { UserDefaults.standard.set(answer, forKey: key) }
        return isOn
    }

    /// Nil when the website doesn't say.
    nonisolated static func answer(in data: Data) -> Bool? {
        struct Answer: Decodable {
            struct Features: Decodable { var listening: Bool? }
            var features: Features?
        }
        return (try? JSONDecoder().decode(Answer.self, from: data))?.features?.listening
    }
}
