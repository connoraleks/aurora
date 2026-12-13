import Foundation
import Observation

/// The reader's Aurora shelf, stats and profile, loaded together for Home and Stats.
@MainActor
@Observable
final class ShelfModel {
    private(set) var entries: [ShelfEntry] = []
    private(set) var stats: ReadingStats?
    private(set) var firstName = "reader"
    /// For sharing the profile link.
    private(set) var username: String?
    /// Full name and photo for the account button and sheet.
    private(set) var displayName: String?
    private(set) var avatarUrl: String?
    /// Your own order within each Library section: entry id -> place (unplaced books absent).
    private(set) var libraryOrder: [UUID: Int] = [:]
    /// Your stacks (books grouped like iPhone folders): names by id, and each stacked book's stack.
    private(set) var stackNames: [UUID: String] = [:]
    private(set) var stackOf: [UUID: UUID] = [:]
    /// The reader's custom shelves ("Favorites", "Cozy fantasy").
    private(set) var collections: [ShelfCollection] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var loadedAt: Date?
    /// Bumps after every finished load (shelf and stats), so views can react once both are in.
    private(set) var version = 0

    @ObservationIgnored private let api: AuroraAPI
    /// When the shelf's covers were last checked for wrong editions (once per launch is plenty).
    @ObservationIgnored private var coversCheckedAt: Date?

    init(api: AuroraAPI) {
        self.api = api
        restoreSnapshot()
    }

    /// In your own order (drag in the Library); Home and the widgets lead with the first.
    var reading: [ShelfEntry] { Bookcase.inLibraryOrder(entries.filter { $0.status == "reading" }, libraryOrder) }
    var upNext: [ShelfEntry] { entries.filter { $0.status == "want_to_read" } }
    var finished: [ShelfEntry] { entries.filter { $0.status == "finished" } }

    func entry(id: UUID) -> ShelfEntry? { entries.first { $0.id == id } }
    func entry(bookId: UUID) -> ShelfEntry? { entries.first { $0.bookId == bookId } }

    /// Loads everything; stats failures don't block the shelf.
    func load(force: Bool = false) async {
        if !force, let loadedAt, Date().timeIntervalSince(loadedAt) < 60 { return }
        isLoading = entries.isEmpty
        var didLoadShelf = false
        error = nil
        async let shelf = api.shelf()
        async let profile = api.myProfile()
        async let stats = api.stats()
        async let collections = api.myCollections()
        async let order = api.libraryOrder()
        async let stacks = api.stacks()
        do {
            entries = try await shelf
            let me = try await profile
            if let name = me?.displayName.split(separator: " ").first { firstName = String(name) }
            username = me?.username
            displayName = me?.displayName
            avatarUrl = me?.avatarUrl
            loadedAt = Date()
            refreshCoversIfNeeded()
            didLoadShelf = true
        } catch {
            self.error = "Couldn't load your library. \(error.localizedDescription)"
        }
        // Before the custom shelves migration is deployed this fails; carry on without them.
        self.collections = (try? await collections) ?? self.collections
        // Likewise before the Library order migration.
        self.libraryOrder = (try? await order) ?? self.libraryOrder
        // And before the stacks migration.
        if let stacks = try? await stacks {
            stackNames = stacks.names
            stackOf = stacks.stackOf
        }
        // Keep the last stats on a failed refresh (offline) rather than blanking them.
        if let fresh = try? await stats { self.stats = fresh }
        isLoading = false
        version += 1
        if didLoadShelf { saveSnapshot() }
    }

    // MARK: - Last-seen copy, for an instant launch

    /// What Home and Library showed last time, saved after each load so the next launch
    /// draws it straight away and refreshes in the background, instead of a spinner.
    private struct Snapshot: Codable {
        var entries: [ShelfEntry]
        var stats: ReadingStats?
        var firstName: String
        var username: String?
        var displayName: String?
        var avatarUrl: String?
        var libraryOrder: [UUID: Int]?
        var stackNames: [UUID: String]?
        var stackOf: [UUID: UUID]?
    }

    nonisolated private static let snapshotDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ShelfSnapshots", isDirectory: true)

    /// One file per account, so a different sign-in never sees someone else's shelf.
    private var snapshotURL: URL? {
        guard let id = api.client.auth.currentUser?.id else { return nil }
        return Self.snapshotDirectory.appendingPathComponent("\(id.uuidString.lowercased()).json")
    }

    private func restoreSnapshot() {
        guard let url = snapshotURL, let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        entries = snapshot.entries
        stats = snapshot.stats
        firstName = snapshot.firstName
        username = snapshot.username
        displayName = snapshot.displayName
        avatarUrl = snapshot.avatarUrl
        libraryOrder = snapshot.libraryOrder ?? [:]
        stackNames = snapshot.stackNames ?? [:]
        stackOf = snapshot.stackOf ?? [:]
    }

    private func saveSnapshot() {
        guard let url = snapshotURL else { return }
        let snapshot = Snapshot(entries: entries, stats: stats, firstName: firstName, username: username, displayName: displayName, avatarUrl: avatarUrl, libraryOrder: libraryOrder, stackNames: stackNames, stackOf: stackOf)
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: Self.snapshotDirectory, withIntermediateDirectories: true)
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// Forgets every saved shelf (sign-out, account deletion).
    nonisolated static func clearSnapshots() {
        try? FileManager.default.removeItem(at: snapshotDirectory)
    }

    /// Fixes wrong-edition covers (a translation's, large print) in the background, then
    /// reloads the shelf if any changed.
    private func refreshCoversIfNeeded() {
        if let coversCheckedAt, Date().timeIntervalSince(coversCheckedAt) < 30 * 60 { return }
        coversCheckedAt = Date()
        Task {
            if let changed = try? await api.refreshCovers(), changed > 0 {
                await load(force: true)
            }
        }
    }

    func refresh() async { await load(force: true) }

    /// Shows cover art the reader just chose (already saved) everywhere at once, instead of
    /// waiting for the whole shelf to reload. Nil goes back to the book's cover.
    func setOwnCover(bookId: UUID, url: String?) {
        guard let i = entries.firstIndex(where: { $0.bookId == bookId }) else { return }
        entries[i].ownCoverUrl = url
        saveSnapshot()
    }

    /// Shows a rating the reader just tapped (the caller saves it) without reloading the shelf.
    func setRating(entryId: UUID, rating: Int?) {
        guard let i = entries.firstIndex(where: { $0.id == entryId }) else { return }
        entries[i].rating = rating
        saveSnapshot()
    }

    func reloadCollections() async {
        if let fresh = try? await api.myCollections() { collections = fresh }
    }

    /// Shows a new order straight away (the caller saves it).
    func setOrder(of collectionId: UUID, entryIds: [UUID]) {
        guard let i = collections.firstIndex(where: { $0.id == collectionId }) else { return }
        let c = collections[i]
        collections[i] = ShelfCollection(id: c.id, name: c.name, description: c.description, entryIds: entryIds)
    }

    /// Shows a Library section's new order at once (saved separately): places 1, 2, 3…
    func setLibraryOrder(_ ids: [UUID]) {
        for (i, id) in ids.enumerated() { libraryOrder[id] = i + 1 }
        saveSnapshot()
    }

    func setCollectionOrder(_ ids: [UUID]) {
        let byId = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0) })
        collections = ids.compactMap { byId[$0] }
    }

    /// Custom shelves holding this entry.
    func collections(containing entryId: UUID) -> [ShelfCollection] {
        collections.filter { $0.entryIds.contains(entryId) }
    }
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
