import Foundation
import Observation

/// Asks for an App Store rating at a happy moment: just after you finish a book.
///
/// Polite by design: never in the first days with the app, at most once per app version, and
/// only on "Finished it today" (never mid-read). iOS adds its own limit on top (it shows the
/// sheet at most three times a year, and people can turn the requests off in Settings).
@MainActor
@Observable
final class ReviewPrompt {
    static let shared = ReviewPrompt()

    /// Bumps when it's a good moment to ask. MainTabView hands that to the system.
    private(set) var askCount = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let version: String

    private enum Key {
        static let firstSeen = "reviewPrompt.firstSeen"
        static let askedVersion = "reviewPrompt.askedVersion"
    }

    /// Days with the app before the first ask.
    nonisolated static let settleDays = 2.0

    init(defaults: UserDefaults = .standard,
         version: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") {
        self.defaults = defaults
        self.version = version
        if defaults.object(forKey: Key.firstSeen) == nil { defaults.set(Date(), forKey: Key.firstSeen) }
    }

    /// Call once a book has been saved as finished today.
    func bookFinished(now: Date = Date()) {
        let firstSeen = defaults.object(forKey: Key.firstSeen) as? Date
        guard Self.shouldAsk(firstSeen: firstSeen, askedVersion: defaults.string(forKey: Key.askedVersion), version: version, now: now) else { return }
        defaults.set(version, forKey: Key.askedVersion)
        askCount += 1
    }

    /// The whole rule, kept apart so it can be tested.
    nonisolated static func shouldAsk(firstSeen: Date?, askedVersion: String?, version: String, now: Date) -> Bool {
        guard let firstSeen, !version.isEmpty, askedVersion != version else { return false }
        return now.timeIntervalSince(firstSeen) >= settleDays * 86_400
    }
}
