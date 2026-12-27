import Foundation
import Observation

/// Every place the reader's books are, and what the app does with all of them alike. The rules
/// are in `PlaceBook` and `PlaceShelf`; a place itself only lists, fetches and lets go (`BookPlace`).
///
/// This is also the one to ask about a book's file, wherever it is kept: `mark` says where it is,
/// `ready` gets it here, `removeDownload` and `remove` let go of it.
@MainActor
@Observable
final class BookPlaces {
    static let shared: BookPlaces = {
        #if DEBUG
        if let sample = SampleHomeServer.store() { return BookPlaces(cloud: .shared, servers: sample, dropbox: SampleDropbox.store(), lending: SampleComputer.store()) }
        #endif
        return BookPlaces(cloud: .shared)
    }()

    let cloud: CloudLibrary
    let folders: LinkedFolderStore
    let servers: HomeServerStore
    let dropbox: DropboxStore
    /// The reader's own computers, and what their clubs lend.
    let lending: BookLendingStore

    /// Books on their way here, by `PlaceBook.id`. Nil until it's known how far.
    private(set) var arriving: [String: Double?] = [:]
    /// Books that didn't arrive, and why, until the next try.
    private(set) var failed: [String: String] = [:]
    /// Places with a "Download all" running.
    private(set) var emptying: Set<PlaceKey> = []

    @ObservationIgnored private weak var library: LibraryStore?
    @ObservationIgnored private var api: AuroraAPI?
    @ObservationIgnored private var reader: UUID?
    @ObservationIgnored private var entries: [ShelfEntry] = []
    @ObservationIgnored private var tasks: [String: Task<LocalBook, Error>] = [:]
    @ObservationIgnored private var askedAt: Date?
    @ObservationIgnored private let defaults: UserDefaults
    private static let declinedKey = "places.declined"
    private static let keepsCopiesKey = "computer.copies.off"

    init(cloud: CloudLibrary, folders: LinkedFolderStore? = nil, servers: HomeServerStore? = nil, dropbox: DropboxStore? = nil, lending: BookLendingStore? = nil, defaults: UserDefaults = .standard) {
        self.cloud = cloud
        self.folders = folders ?? LinkedFolderStore()
        self.servers = servers ?? HomeServerStore()
        self.dropbox = dropbox ?? DropboxStore()
        self.lending = lending ?? BookLendingStore(defaults: defaults)
        self.defaults = defaults
    }

    // MARK: - The places

    /// Every connected place, iCloud first.
    var all: [any BookPlace] {
        let cloud: [any BookPlace] = cloud.isOn ? [cloud] : []
        let dropbox: [any BookPlace] = dropbox.place.map { [$0] } ?? []
        return cloud + lending.computers + servers.servers + dropbox + folders.places
    }

    var keys: [PlaceKey] { all.map { $0.key } }

    func place(_ key: PlaceKey) -> (any BookPlace)? { key == .loans ? lending.loans : all.first { $0.key == key } }

    /// Under a list of the reader's files: where they are.
    var whereabouts: String {
        let elsewhere = all.contains { $0.key.kind.keepsItsBooks }
        if elsewhere { return "Your files stay in your own places and on this \(DeviceName.casual)." }
        return cloud.isOn ? "Ebooks and comics are in your iCloud, and audiobooks stay on this \(DeviceName.casual)." : "Books and audiobooks stay on this \(DeviceName.casual)."
    }

    /// Whether books can be somewhere other than on this device.
    var keepsBooksElsewhere: Bool { all.contains { $0.key.kind == .iCloud || $0.key.kind.keepsItsBooks } }

    func connect(library: LibraryStore, reader: UUID, api: AuroraAPI?) {
        self.library = library
        self.reader = reader
        self.api = api
        lending.connect(library: library, reader: reader, desk: api)
        Task { await refreshIfStale() }
    }

    /// Signed out. The places stay connected: they belong to this device, like the files on it.
    func disconnect(reader: UUID) {
        guard self.reader == reader else { return }
        self.reader = nil
        for task in tasks.values { task.cancel() }
        lending.disconnect()
        api = nil
        entries = []
        askedAt = nil
    }

    /// The reader's library loaded again: a place may have a book they track now.
    func shelfChanged(_ entries: [ShelfEntry]) {
        self.entries = entries
        cloud.shelfChanged(entries)
        join()
    }

    /// Asks the places that keep their books what they have, when it has been a while. Folders wait
    /// until their page is opened: reading one can wake a drive.
    func refreshIfStale() async {
        // A borrowed book's last day may have passed, with a connection or without.
        lending.tidy()
        guard askedAt.map({ Date().timeIntervalSince($0) > 15 * 60 }) ?? true else { return }
        askedAt = Date()
        await lending.refresh()
        join()
        await refresh(keys.filter(\.kind.keepsItsBooks))
    }

    func refresh(_ which: [PlaceKey]) async {
        await withTaskGroup(of: Void.self) { group in
            for key in which { group.addTask { await self.refresh(key) } }
        }
    }

    func refresh(_ key: PlaceKey) async {
        guard let place = place(key) else { return }
        await place.refresh()
        guard place.reach == .ready, key.kind.keepsItsBooks, let library else { return }
        for id in PlaceShelf.gone(from: key, listed: place.books, library: library.books) {
            if let book = library.book(id: id) { library.remove(book) }
        }
        join()
        if let computer = place as? MyComputer, copiesToComputer { computer.copyBooks(from: cloud) }
    }

    /// Whether the reader's computer gets a copy of what is in their iCloud. Yes, until they say no.
    var copiesToComputer: Bool {
        get { access(keyPath: \.copiesToComputer); return !defaults.bool(forKey: Self.keepsCopiesKey) }
        set {
            withMutation(keyPath: \.copiesToComputer) { defaults.set(!newValue, forKey: Self.keepsCopiesKey) }
            for computer in lending.computers { if newValue { computer.copyBooks(from: cloud) } else { computer.stopCopying() } }
        }
    }

    /// After something was shared, answered or returned.
    func lendingChanged() async {
        await lending.changed()
        join()
    }

    /// The library's row for a clubmate's book, which keeps the reader's place in it. It goes to the
    /// very book the club shares it as.
    func borrowed(_ file: BookLending.File, from owner: String) -> LocalBook? {
        guard let library else { return nil }
        let book = PlaceBook(id: PlaceKey.loans.ref(file.id.uuidString), title: file.book.title, authors: file.book.authors, format: file.format, isCataloged: true)
        let row = library.books.first { $0.sourceKey == book.id } ?? {
            let new = LocalBook(away: book)
            library.add(new)
            return new
        }()
        if row.lentBy != owner { library.update(row.id) { $0.lentBy = owner } }
        if !row.isLinked, let entry = entries.first(where: { $0.book.id == file.book.id }) { library.link(row.id, to: entry, api: api) }
        return library.book(id: row.id)
    }

    /// Books in a place that surely are ones the reader tracks.
    private func join() {
        guard let library else { return }
        guard !entries.isEmpty else { return }
        let books = all.filter { $0.key.kind.keepsItsBooks }.flatMap { $0.books }
        for join in PlaceShelf.joins(books, entries: entries, library: library.books, declined: declined) {
            guard let entry = entries.first(where: { $0.id == join.entryId }) else { continue }
            let file = LocalBook(away: join.book)
            library.add(file)
            library.link(file.id, to: entry, api: api)
        }
    }

    /// Lets go of a place. Books that were only there leave the reader's files; the ones downloaded
    /// stay, as this device's own.
    func disconnect(_ key: PlaceKey) {
        guard let place = place(key) else { return }
        stopEmptying(key)
        for (ref, task) in tasks where PlaceKey.parse(ref)?.key == key { task.cancel() }
        place.disconnect()
        guard key.kind.keepsItsBooks, let library else { return }
        for book in library.books where book.home == key {
            if book.isAway { library.remove(book) } else { library.update(book.id) { $0.sourceKey = nil } }
        }
        declined = declined.filter { PlaceKey.parse($0)?.key != key }
        library.filesChanged?()
    }

    private var declined: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.declinedKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.declinedKey) }
    }

    // MARK: - Bringing books here

    /// The library's row for a book in a place, once it is on this device.
    func here(_ book: PlaceBook) -> LocalBook? {
        guard let library, let place = book.key.flatMap(place), let copy = place.copy(of: book, in: library), !copy.isAway else { return nil }
        return copy
    }

    /// Brings a book here, or finds it here already. Asked twice, both wait for the same download;
    /// it goes on when a screen that asked is closed, until `stop`.
    @discardableResult
    func bring(_ book: PlaceBook) async throws -> LocalBook {
        if let copy = here(book) { return copy }
        if let running = tasks[book.id] { return try await running.value }
        guard let library, let place = book.key.flatMap(place) else { throw PlaceProblem.disconnected }
        let task = Task { () -> LocalBook in
            let file = try await place.bring(book, into: library) { [weak self] part in
                if self?.arriving[book.id] != nil { self?.arriving[book.id] = .some(part) }
            }
            if file.coverFileName == nil, let cover = await place.cover(of: book, width: 800) { library.setCover(cover, for: file.id) }
            // They had this very book: they read their own, and the borrowed one goes back.
            if place.key == .loans, !file.isBorrowed, let borrowed = UUID(uuidString: book.inside) { Task { await self.lending.giveBack(borrowed) } }
            return self.settle(file, library: library)
        }
        tasks[book.id] = task
        arriving[book.id] = .some(nil)
        failed[book.id] = nil
        defer {
            tasks[book.id] = nil
            arriving[book.id] = nil
        }
        do {
            return try await task.value
        } catch {
            if task.isCancelled {
                PlaceFiles.clear(book.id)
                throw CancellationError()
            }
            failed[book.id] = ErrorText.reason(error)
            throw error
        }
    }

    /// A file that just arrived goes to the book it surely is, as one added by hand does.
    private func settle(_ file: LocalBook, library: LibraryStore) -> LocalBook {
        if !file.isLinked, let entry = FileMatch.entry(for: file, in: entries, taken: library.taken(like: file)) {
            library.link(file.id, to: entry, api: api)
        } else if let entry = entries.first(where: { $0.id == file.shelfEntryId }) {
            library.noteLength(of: file.id, for: entry, api: api)
        }
        // The page it was left on, on another device.
        PlaceSync.shared.filesArrived()
        return library.book(id: file.id) ?? file
    }

    func stop(_ ref: String) { tasks[ref]?.cancel() }

    /// Brings everything in a place that isn't here yet, one at a time. Returns how many didn't come.
    @discardableResult
    func bringAll(from key: PlaceKey) async -> Int {
        guard let place = place(key), emptying.insert(key).inserted else { return 0 }
        defer { emptying.remove(key) }
        var missed = 0
        for book in place.books where here(book) == nil {
            // "Stop", or it was disconnected.
            guard emptying.contains(key) else { break }
            do {
                try await bring(book)
            } catch is CancellationError {
                continue
            } catch {
                missed += 1
                // Nothing else will come either: don't knock a hundred times.
                if place.reach.trouble != nil || error is PlaceProblem { break }
            }
        }
        return missed
    }

    func stopEmptying(_ key: PlaceKey) {
        guard emptying.remove(key) != nil else { return }
        for (ref, task) in tasks where PlaceKey.parse(ref)?.key == key { task.cancel() }
    }

    // MARK: - One book's file

    /// Where a book's file is, for its row and menu.
    enum Mark: Equatable {
        case iCloud(CloudLibrary.Mark)
        /// In a place that keeps its books, and not here.
        case away(PlaceKind), arriving(PlaceKind, Double?), failed(PlaceKind)
        /// Here, and in such a place too: the download can go.
        case here(PlaceKind)
    }

    func mark(for book: LocalBook) -> Mark? {
        guard let home = book.home, let ref = book.sourceKey else { return cloud.mark(for: book).map(Mark.iCloud) }
        if let part = arriving[ref] { return .arriving(home.kind, part) }
        guard book.isAway else { return .here(home.kind) }
        return failed[ref] == nil ? .away(home.kind) : .failed(home.kind)
    }

    /// Brings a listed book's file here and returns the book, ready to open.
    func ready(_ id: UUID) async throws -> LocalBook {
        guard let library, let book = library.book(id: id), book.isAway else { return try await cloud.download(id) }
        guard let home = book.home, let ref = book.sourceKey else { return try await cloud.download(id) }
        guard let place = place(home) else { throw PlaceProblem.disconnected }
        // Its place may not have answered since the app opened: what the library knows is enough.
        return try await bring(place.books.first { $0.id == ref } ?? PlaceBook(book, ref: ref))
    }

    /// Frees the space a book takes here. Its place still has it, and so does the library.
    func removeDownload(_ book: LocalBook) {
        guard book.home != nil else { return cloud.removeDownload(book) }
        library?.letGoOfFile(book.id)
    }

    /// Whether removing a book also deletes its file from every device. Only iCloud's: files
    /// on a server or in Dropbox are never touched.
    func removesEverywhere(_ book: LocalBook) -> Bool { cloud.removesEverywhere(book) }

    /// Takes a book out of the reader's files.
    func remove(_ book: LocalBook, from library: LibraryStore) {
        // Or it would join again the next time its place answers.
        if let borrowed = book.borrowedFile {
            if let ref = book.sourceKey { stop(ref) }
            library.remove(book)
            Task { await lending.giveBack(borrowed) }
            return
        }
        if book.home != nil, let ref = book.sourceKey {
            declined.insert(ref)
            stop(ref)
        }
        cloud.remove(book, from: library)
    }

    /// A file added a moment ago that turned out to be the wrong one.
    func takeBack(_ book: LocalBook, from library: LibraryStore) {
        remove(library.book(id: book.id) ?? book, from: library)
    }
}
