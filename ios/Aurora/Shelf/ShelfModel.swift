import Foundation
import Observation

/// The reader's Aurora shelf, stats and profile, loaded together for Home and Stats.
@MainActor
@Observable
final class ShelfModel {
    private(set) var entries: [ShelfEntry] = []
    private(set) var stats: ReadingStats?
    private(set) var firstName = "reader"
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var loadedAt: Date?
    /// Bumps after every finished load (shelf and stats), so views can react once both are in.
    private(set) var version = 0

    @ObservationIgnored private let api: AuroraAPI

    init(api: AuroraAPI) {
        self.api = api
    }

    var reading: [ShelfEntry] { entries.filter { $0.status == "reading" } }
    var upNext: [ShelfEntry] { entries.filter { $0.status == "want_to_read" } }
    var finished: [ShelfEntry] { entries.filter { $0.status == "finished" } }

    func entry(id: UUID) -> ShelfEntry? { entries.first { $0.id == id } }
    func entry(bookId: UUID) -> ShelfEntry? { entries.first { $0.bookId == bookId } }

    /// Loads everything; stats failures don't block the shelf.
    func load(force: Bool = false) async {
        if !force, let loadedAt, Date().timeIntervalSince(loadedAt) < 60 { return }
        isLoading = entries.isEmpty
        error = nil
        async let shelf = api.shelf()
        async let profile = api.myProfile()
        async let stats = api.stats()
        do {
            entries = try await shelf
            if let name = (try await profile)?.displayName.split(separator: " ").first { firstName = String(name) }
            loadedAt = Date()
        } catch {
            self.error = "Couldn't load your shelf. \(error.localizedDescription)"
        }
        self.stats = try? await stats
        isLoading = false
        version += 1
    }

    func refresh() async { await load(force: true) }
}

/// Greeting copy for Home, mirroring the website's `partOfDay`.
enum Greeting {
    static func parts(now: Date = Date(), calendar: Calendar = .current) -> (overline: String, greeting: String) {
        let hour = calendar.component(.hour, from: now)
        let weekday = now.formatted(.dateTime.weekday(.wide))
        let part = hour < 5 ? "night" : hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening"
        return ("\(weekday) \(part)", hour < 5 ? "Up late" : "Good \(part)")
    }
}
