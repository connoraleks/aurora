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
    /// Your own places on the one Read shelf of "Group by Status" (placed books only).
    private(set) var readOrder: [UUID: Int] = [:]
    /// Your stacks (books grouped like iPhone folders): names by id, and each stacked book's stack.
    private(set) var stackNames: [UUID: String] = [:]
    private(set) var stackOf: [UUID: UUID] = [:]
    /// Your own order inside each stack: entry id -> place (unplaced books absent).
    private(set) var stackOrder: [UUID: Int] = [:]
    /// The reader's custom shelves ("Favorites", "Cozy fantasy").
    private(set) var collections: [ShelfCollection] = []
    /// False until the custom shelves have loaded once: until then "none" may only mean "not yet".
    private(set) var collectionsLoaded = false
    /// Your own tags on your copies ("comfort read"), and every tag you use. Only you see them.
    private(set) var tags = BookTags.Index.empty
    /// Your copies only you see (none before the private-books migration is live).
    private(set) var privateCopies: Set<UUID> = []
    /// Your paper copies on the lending shelf or out with a friend, and friends' books you have
    /// or asked for (none before the lending migration is live).
    private(set) var lending: [MyCopy] = []
    private(set) var borrowing: [Borrowing] = []
    /// The Library's Lending and Borrowed shelves, made from those two.
    private(set) var loanShelves: [LoanShelf] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var loadedAt: Date?
    /// Bumps when a load has your books in, so views can react. Stats follow: see settledVersion.
    private(set) var version = 0
    /// Bumps once a load's slower extras (stats, automatic stack names) are in too.
    private(set) var settledVersion = 0

    /// The year whose goal card was closed on this phone, until the website's answer says so too.
    private var closedGoalPrompt: Int?

    @ObservationIgnored private let api: AuroraAPI
    /// When the shelf's covers were last checked for wrong editions (once per launch is plenty).
    @ObservationIgnored private var coversCheckedAt: Date?
    /// Counts loads and on-screen changes, so an answer that was asked for before a newer
    /// one (or before a change shown ahead of its save) never overwrites it.
    @ObservationIgnored private var loadGeneration = 0
    /// Books with a picked status still being saved.
    @ObservationIgnored private var statusPicks = StatusPicks()
    /// The newest load's stats, still on their way.
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// The newest load, while your books are on their way.
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(api: AuroraAPI) {
        self.api = api
        restoreSnapshot()
    }

    #if DEBUG
    /// A shelf that holds just these books, with nothing loaded or saved (StackUseTests).
    init(api: AuroraAPI, showing entries: [ShelfEntry]) {
        self.api = api
        self.entries = entries
    }
    #endif

    /// The book you were last in first (read in the app, logged, started); Home and the
    /// widgets lead with it. The Library's Reading now section puts it first too (the server
    /// moves it to the front, keeping the rest in your order).
    var reading: [ShelfEntry] { Bookcase.byRecentActivity(entries.filter { $0.status == "reading" }) }
    var upNext: [ShelfEntry] { entries.filter { $0.status == "want_to_read" } }
    var finished: [ShelfEntry] { entries.filter { $0.status == "finished" } }

    func entry(id: UUID) -> ShelfEntry? { entries.first { $0.id == id } }
    func entry(bookId: UUID) -> ShelfEntry? { entries.first { $0.bookId == bookId } }

    /// Loads everything. Your books show as soon as they are in: one round of requests
    /// straight to the database, where your books come with where you put them. Stats and automatic stack names go through the website,
    /// which is slower, so they follow without holding up the shelf, a save or a sheet.
    ///
    /// The load is the shelf's own: a screen's `.task` ends when something covers the screen (a
    /// notification opening a book over Home), and a load that ended with it left every book
    /// looking as if it weren't in your library.
    func load(force: Bool = false) async {
        if !force {
            if let loadedAt, Date().timeIntervalSince(loadedAt) < 60 { return }
            if let loading { return await loading.value }
        }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = entries.isEmpty
        error = nil
        let task = Task { await fetch(generation) }
        loading = task
        await task.value
        if loading == task { loading = nil }
    }

    private func fetch(_ generation: Int) async {
        let api = self.api
        let lateStats = Task { try? await api.stats() }
        let lateNames = Task { try? await api.automaticStackNames() }
        async let library = api.library()
        async let profile = api.myProfile()
        async let collections = api.myCollections()
        async let names = api.stackNames()
        async let tags = api.myBookTags()
        async let privateCopies = api.privateCopies()
        async let lending = api.myLending()
        async let borrowing = api.myBorrowing()

        let loaded: (library: (entries: [ShelfEntry], placement: ShelfPlacement), me: ProfileSummary?)?
        var failure: String?
        do {
            loaded = (library: try await library, me: try await profile)
        } catch {
            loaded = nil
            failure = "Couldn't load your library. \(ErrorText.reason(error))"
        }
        // If one of these fails, carry on with what was there.
        let freshCollections = try? await collections
        let freshNames = try? await names
        let freshTags = try? await tags
        let freshPrivate = try? await privateCopies
        let freshLoans = (lending: await lending, borrowing: await borrowing)
        // A newer load, or a change shown ahead of its save, is in charge now.
        guard generation == loadGeneration else {
            lateStats.cancel()
            lateNames.cancel()
            return
        }
        // Everything at once, so the Library draws the new state in one pass.
        if let loaded {
            entries = SeriesShelf.withTitleSeries(loaded.library.entries)
            // Where you put them came with the same rows.
            libraryOrder = loaded.library.placement.libraryOrder
            readOrder = loaded.library.placement.readOrder
            stackOf = loaded.library.placement.stackOf
            stackOrder = loaded.library.placement.stackOrder
            if let name = loaded.me?.displayName, !name.isEmpty { firstName = Words.firstName(name) }
            username = loaded.me?.username
            displayName = loaded.me?.displayName
            avatarUrl = loaded.me?.avatarUrl
            loadedAt = Date()
            refreshCoversIfNeeded()
        }
        error = failure
        self.collections = freshCollections ?? self.collections
        if freshCollections != nil { collectionsLoaded = true }
        stackNames = freshNames ?? stackNames
        self.tags = freshTags ?? self.tags
        self.privateCopies = freshPrivate ?? self.privateCopies
        showLoans(freshLoans)
        isLoading = false
        version += 1
        Perf.mark("shelf.rows")
        let didLoadShelf = loaded != nil
        if didLoadShelf { saveSnapshot() }

        // Stacks not renamed by hand are named by the website (series, looked up if missing).
        // The stored names above are already right unless a stack is brand new.
        Task { [weak self] in
            guard let names = await lateNames.value, let self, generation == self.loadGeneration else { return }
            var changed = false
            for (id, name) in names where self.stackNames[id] != nil && self.stackNames[id] != name {
                self.stackNames[id] = name
                changed = true
            }
            if changed, didLoadShelf { self.saveSnapshot() }
        }
        settling = Task { [weak self] in
            let fresh = await lateStats.value
            guard let self, generation == self.loadGeneration else { return }
            // Keep the last stats on a failed refresh (offline) rather than blanking them.
            if let fresh { self.stats = fresh }
            self.settledVersion += 1
            Perf.mark("shelf.settled")
            if didLoadShelf { self.saveSnapshot() }
        }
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
        var readOrder: [UUID: Int]?
        var stackNames: [UUID: String]?
        var stackOf: [UUID: UUID]?
        var stackOrder: [UUID: Int]?
        var tags: [UUID: [String]]?
        var privateCopies: [UUID]?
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
        entries = SeriesShelf.withTitleSeries(snapshot.entries)
        stats = snapshot.stats
        firstName = snapshot.firstName
        username = snapshot.username
        displayName = snapshot.displayName
        avatarUrl = snapshot.avatarUrl
        libraryOrder = snapshot.libraryOrder ?? [:]
        readOrder = snapshot.readOrder ?? [:]
        stackNames = snapshot.stackNames ?? [:]
        stackOf = snapshot.stackOf ?? [:]
        stackOrder = snapshot.stackOrder ?? [:]
        tags = BookTags.Index(byEntry: snapshot.tags ?? [:])
        privateCopies = Set(snapshot.privateCopies ?? [])
    }

    private func saveSnapshot() {
        guard let url = snapshotURL else { return }
        let snapshot = Snapshot(entries: entries, stats: stats, firstName: firstName, username: username, displayName: displayName, avatarUrl: avatarUrl, libraryOrder: libraryOrder, readOrder: readOrder, stackNames: stackNames, stackOf: stackOf, stackOrder: stackOrder, tags: tags.byEntry, privateCopies: Array(privateCopies))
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

    /// Reloads only what you lend and borrow: a friend was answered, or a book went back.
    func reloadLoans() async {
        async let lending = api.myLending()
        async let borrowing = api.myBorrowing()
        showLoans((lending: await lending, borrowing: await borrowing))
    }

    private func showLoans(_ fresh: (lending: [MyCopy]?, borrowing: [Borrowing]?)) {
        lending = fresh.lending ?? lending
        borrowing = fresh.borrowing ?? borrowing
        loanShelves = Lending.loanShelves(lending: lending, borrowing: borrowing, entries: entries.map { (id: $0.id, bookId: $0.bookId) }, today: Lending.today())
    }

    /// The friend's copy behind a book's page, while you have it.
    func borrowed(bookId: UUID) -> Borrowing? { borrowing.first { $0.isHeld(bookId: bookId) } }

    /// Reloads your books (returns once they're in; stats follow).
    func refresh() async { await load(force: true) }

    /// Reloads and waits for the stats too: pull to refresh, and changes that only stats show.
    func refreshEverything() async {
        await load(force: true)
        await settling?.value
    }

    // MARK: - Home's goal card

    /// The year Home asks for a goal for, or nil when it doesn't ask.
    var goalPrompt: Int? { stats?.goalPrompt == closedGoalPrompt ? nil : stats?.goalPrompt }

    /// Puts the card away at once, in the last-seen copy too, and saves that on the account.
    func closeGoalPrompt() {
        guard let year = goalPrompt else { return }
        goalWasSet()
        Task { try? await api.closeGoalPrompt(year: year) }
    }

    /// The year has a goal now: Home stops asking at once, ahead of the next stats.
    func goalWasSet() {
        guard let year = goalPrompt else { return }
        closedGoalPrompt = year
        stats?.goalPrompt = nil
        saveSnapshot()
    }

    // MARK: - Changes shown before the next reload

    /// Shows a book in another status at once (the caller saves it, then refreshes). Like the
    /// database, a book that changes status loses its place and its stack.
    func setStatus(_ status: String, for ids: [UUID]) {
        loadGeneration += 1
        let moving = Set(ids)
        var changed = Set<UUID>()
        // Starting a book makes it Home's main book, as the database will (last_active_at).
        let now = Timestamp.string(Date())
        for i in entries.indices where moving.contains(entries[i].id) && entries[i].status != status {
            entries[i].status = status
            libraryOrder[entries[i].id] = nil
            readOrder[entries[i].id] = nil
            changed.insert(entries[i].id)
            if status == "reading" { entries[i].lastActiveAt = now }
        }
        leaveStacks(changed)
    }

    /// Shows how books were read at once (the caller saves it, then refreshes).
    func setFormat(_ format: ReadingFormat?, for ids: [UUID]) {
        loadGeneration += 1
        let changing = Set(ids)
        for i in entries.indices where changing.contains(entries[i].id) { entries[i].format = format?.rawValue }
    }

    /// Shows books in a stack at once: the stack `stackBooks` just returned, named `name` when new.
    func setStack(_ stack: UUID, name: String?, for ids: [UUID]) {
        loadGeneration += 1
        if stackNames[stack] == nil { stackNames[stack] = name ?? "Stack" }
        // A book starts unplaced in the stack it joins, as in the database.
        for id in ids where stackOf[id] != stack {
            stackOf[id] = stack
            stackOrder[id] = nil
        }
        saveSnapshot()
    }

    /// The books of a stack, in the order it shows them.
    func entries(inStack stack: UUID) -> [ShelfEntry] {
        Bookcase.stackOrder(entries.filter { stackOf[$0.id] == stack }, positions: stackOrder, libraryOrder: libraryOrder)
    }

    /// Shows a stack's new order at once (saved separately): places 1, 2, 3…
    func setStackOrder(_ ids: [UUID]) {
        for (i, id) in ids.enumerated() { stackOrder[id] = i + 1 }
        saveSnapshot()
    }

    /// Shows books out of their stack at once (a stack left with one book comes apart).
    func clearStack(for ids: [UUID]) {
        loadGeneration += 1
        leaveStacks(Set(ids))
        saveSnapshot()
    }

    /// Takes removed books off the screen at once.
    func removeEntries(_ ids: [UUID]) {
        loadGeneration += 1
        let gone = Set(ids)
        entries.removeAll { gone.contains($0.id) }
        leaveStacks(gone)
        for id in gone {
            libraryOrder[id] = nil
            readOrder[id] = nil
        }
        collections = collections.map { c in
            ShelfCollection(id: c.id, name: c.name, description: c.description, entryIds: c.entryIds.filter { !gone.contains($0) })
        }
        saveSnapshot()
    }

    private func leaveStacks(_ ids: Set<UUID>) {
        let left = Set(ids.compactMap { stackOf[$0] })
        for id in ids {
            stackOf[id] = nil
            stackOrder[id] = nil
        }
        for stack in left {
            let rest = stackOf.filter { $0.value == stack }.map(\.key)
            guard rest.count < 2 else { continue }
            for id in rest {
                stackOf[id] = nil
                stackOrder[id] = nil
            }
            stackNames[stack] = nil
        }
    }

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

    /// Shows a status the reader just picked, at once. The caller saves it and hands the answer
    /// to `statusAnswered`.
    func setStatus(entryId: UUID, status: String) {
        guard let i = entries.firstIndex(where: { $0.id == entryId }) else { return }
        loadGeneration += 1
        statusPicks.picked(entryId, showing: entries[i].status)
        entries[i].status = status
    }

    /// A picked status was saved, or wasn't. Once no pick on this book is still waiting, it
    /// shows the last one that did save, and this returns true: time to refresh.
    func statusAnswered(entryId: UUID, status: String, saved: Bool) -> Bool {
        guard statusPicks.isWaiting(entryId) else { return true }
        guard let show = statusPicks.answered(entryId, status: status, saved: saved) else { return false }
        if let i = entries.firstIndex(where: { $0.id == entryId }), entries[i].status != show { entries[i].status = show }
        return true
    }

    func reloadCollections() async {
        if let fresh = try? await api.myCollections() {
            collections = fresh
            collectionsLoaded = true
        }
    }

    /// Shows a copy's tags at once (the caller saves the change).
    func setTags(_ tags: [String], on entryId: UUID) {
        self.tags = self.tags.setting(tags, on: entryId)
        saveSnapshot()
    }

    /// Shows a copy as private (or shared) at once; the caller saves the change.
    func setPrivate(_ on: Bool, entryId: UUID) {
        if on { privateCopies.insert(entryId) } else { privateCopies.remove(entryId) }
        saveSnapshot()
    }

    func reloadPrivate() async {
        if let fresh = try? await api.privateCopies() {
            privateCopies = fresh
            saveSnapshot()
        }
    }

    func reloadTags() async {
        if let fresh = try? await api.myBookTags() {
            tags = fresh
            saveSnapshot()
        }
    }

    /// Shows a new order straight away (the caller saves it).
    func setOrder(of collectionId: UUID, entryIds: [UUID]) {
        guard let i = collections.firstIndex(where: { $0.id == collectionId }) else { return }
        let c = collections[i]
        collections[i] = ShelfCollection(id: c.id, name: c.name, description: c.description, entryIds: entryIds)
    }

    /// Shows a Library section's new order at once (saved separately): places 1, 2, 3…
    /// A Reading book dragged to the front becomes Home's main book, as rpc reorder_library
    /// does on the server: the first book, if it wasn't first already and isn't in a stack.
    func setLibraryOrder(_ ids: [UUID]) {
        let wasFirst = Self.firstInLibraryOrder(ids, order: libraryOrder, updatedAt: { id in self.entry(id: id)?.updatedAt ?? "" })
        for (i, id) in ids.enumerated() { libraryOrder[id] = i + 1 }
        if let first = ids.first, first != wasFirst, stackOf[first] == nil,
           let i = entries.firstIndex(where: { $0.id == first }), entries[i].status == "reading" {
            entries[i].lastActiveAt = Timestamp.string(Date())
        }
        saveSnapshot()
    }

    /// Shows the Read shelf's new order at once (saved separately): places 1, 2, 3…
    func setReadOrder(_ ids: [UUID]) {
        for (i, id) in ids.enumerated() { readOrder[id] = i + 1 }
        saveSnapshot()
    }

    /// The book the Library showed first among `ids`: placed books by place, unplaced ones (0)
    /// ahead of them, newest update first. Same rule as rpc reorder_library.
    static func firstInLibraryOrder(_ ids: [UUID], order: [UUID: Int], updatedAt: (UUID) -> String) -> UUID? {
        ids.min { a, b in
            let pa = order[a] ?? 0, pb = order[b] ?? 0
            return pa != pb ? pa < pb : updatedAt(a) > updatedAt(b)
        }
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

/// Status picks shown before they are saved: for each book, the last status that did save and
/// how many picks have no answer yet. Two quick picks that both fail end on the saved status,
/// not on the first pick; a failed pick followed by one that saves ends on the one that saved.
struct StatusPicks {
    private var books: [UUID: (saved: String, waiting: Int)] = [:]

    func isWaiting(_ entryId: UUID) -> Bool { books[entryId] != nil }

    /// A pick is about to show over `showing`, the status on screen now.
    mutating func picked(_ entryId: UUID, showing: String) {
        let picks = books[entryId]
        books[entryId] = (saved: picks?.saved ?? showing, waiting: (picks?.waiting ?? 0) + 1)
    }

    /// A pick was saved, or wasn't. While another pick on the book is still waiting this is
    /// nil; once none is, it is the status to show: the last one that did save.
    mutating func answered(_ entryId: UUID, status: String, saved: Bool) -> String? {
        guard var picks = books[entryId] else { return nil }
        if saved { picks.saved = status }
        picks.waiting -= 1
        books[entryId] = picks.waiting > 0 ? picks : nil
        return picks.waiting > 0 ? nil : picks.saved
    }
}
