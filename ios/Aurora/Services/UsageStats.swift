import CryptoKit
import Foundation
import SwiftUI
import UIKit

/// Anonymous usage stats (TelemetryDeck). Mirrors src/domain/usage-stats.ts: same event names,
/// same screen names, same salt, so the website and the app land in one chart.
///
/// What's sent: the event, a screen name, "ios", the app version and a one-way hash of the
/// account id. Never names, emails, book titles, club names or anything typed. Switched off
/// in Settings → Help improve Book Worms (AppStorage `UsageStats.optOutKey`).
enum UsageStats {
    /// Set once the TelemetryDeck app exists (same value as TELEMETRYDECK_APP_ID). Empty = off.
    static let appID = "7E263679-739B-4B85-B3D4-3ADC5F8C6D26"
    /// The organization's namespace endpoint (same as TELEMETRYDECK_URL).
    static let endpoint = URL(string: "https://nom.telemetrydeck.com/v2/namespace/com.bookworms/")!
    static let salt = "bookworms-usage-v1"
    /// Holds "off" when the reader opted out (same name as the website's cookie).
    static let optOutKey = "aurora-usage-stats"

    enum Event: String {
        case screenViewed = "Screen.viewed"
        case onboardingFinished = "Onboarding.finished"
        case bookAdded = "Book.added"
        case progressLogged = "Progress.logged"
        case clubJoined = "Club.joined"
        case feedbackSent = "Feedback.sent"
        case readerOpened = "Reader.opened"
    }

    /// One per launch, so TelemetryDeck can tell visits apart.
    private static let sessionID = UUID().uuidString
    private static let lock = NSLock()
    nonisolated(unsafe) private static var clientUser: String?

    /// Called on sign-in and sign-out (AuthModel).
    static func setUser(_ userId: UUID?) {
        lock.withLock { clientUser = userId.map(hash) }
    }

    static func hash(_ userId: UUID) -> String {
        // Matches the website: sha256("<salt>:<lowercased uuid>").
        let digest = SHA256.hash(data: Data("\(salt):\(userId.uuidString.lowercased())".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Whether stats can be sent at all. Settings shows the switch only then.
    static var isConfigured: Bool { !appID.isEmpty }

    static var isOff: Bool { UserDefaults.standard.string(forKey: optOutKey) == "off" }

    static func send(_ event: Event, _ payload: [String: String] = [:]) {
        guard !appID.isEmpty, !isOff, let user = lock.withLock({ clientUser }) else { return }
        var body: [String: Any] = [
            "appID": appID,
            "clientUser": user,
            "sessionID": sessionID,
            "type": event.rawValue,
            "isTestMode": isTestMode,
        ]
        var data: [String: String] = ["BookWorms.platform": "ios"]
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            data["TelemetryDeck.AppInfo.version"] = version
        }
        data["TelemetryDeck.Device.systemVersion"] = UIDevice.current.systemVersion
        data.merge(payload) { _, new in new }
        body["payload"] = data
        guard let json = try? JSONSerialization.data(withJSONObject: [body]) else { return }
        var request = URLRequest(url: endpoint, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = json
        // Best-effort: a lost signal is fine.
        URLSession.shared.dataTask(with: request).resume()
    }

    static func screen(_ name: String) {
        send(.screenViewed, ["Screen.name": name])
    }

    private static var isTestMode: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
}

extension View {
    /// Counts an opening of this screen (same names as the website's screenName()).
    func usageScreen(_ name: String) -> some View {
        onAppear { UsageStats.screen(name) }
    }
}
