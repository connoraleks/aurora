import Foundation
import Observation

/// Where an `aurora://` link (from a widget) asked to go. `MainTabView` and `HomeView`
/// pick it up and clear it once handled.
@MainActor
@Observable
final class DeepLinks {
    enum Route: Equatable {
        case home
        case stats
        /// An Aurora book id: Home opens it (the reader if the file is on this device).
        case book(UUID)
        /// In-app only (Home's getting-started steps): switch to that tab.
        case shelf, clubs, friends
    }

    var pending: Route?

    /// Returns true if the link was one of ours.
    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard url.scheme == "aurora", let route = Self.route(for: url) else { return false }
        pending = route
        return true
    }

    nonisolated static func route(for url: URL) -> Route? {
        switch url.host {
        case "home": return .home
        case "stats": return .stats
        case "book":
            guard let id = url.pathComponents.dropFirst().first.flatMap(UUID.init(uuidString:)) else { return nil }
            return .book(id)
        default: return nil
        }
    }
}
