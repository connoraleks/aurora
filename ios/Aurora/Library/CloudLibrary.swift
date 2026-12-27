import Foundation
import Observation
import UIKit

/// Your ebooks and comics in your own iCloud, on every device you read on. The rules are in
/// `CloudShelf`; this carries them out.
///
/// Off until you say yes (`CloudLibraryCard`, or Settings). Once on, books you add are copied to
/// the Book Worms folder in your iCloud Drive, and books from your other devices, or put in that
/// folder by hand, show up here. A file comes down the first time you open its book.
///
/// Without iCloud (signed out, switched off, or a build without the entitlement) nothing
/// changes: books are on this device, as they always were.
@MainActor
@Observable
final class CloudLibrary {
    static let shared = CloudLibrary()

    /// Info.plist's NSUbiquitousContainers and Aurora.entitlements name the same one.
    static let container = "iCloud.com.connoraleks.aurora"
    /// Where the answer was kept when it was the device's, not the account's.
    private static let deviceChoiceKey = "cloud.books"
    private static let doublesKey = "cloud.doubles"

    enum Availability { case unknown, signedOut, ready }

    /// Where one book's file is, for its row and menu.
    enum Mark: Equatable {
        case inCloudOnly, downloading(Double?), failed, uploading, inCloud
        /// It isn't in iCloud though the others are: deleted from the folder, or iCloud is full.
        case onlyHere, noRoom
    }

    private(set) var availability = Availability.unknown
    /// This reader's yes or no, on this device. Nil until asked: one account's yes never puts
    /// another's books in iCloud.
    private(set) var choice: Bool?
    /// What is in the folder. Nil until iCloud has said.
    private(set) var listing: CloudListing?
    private(set) var downloading: Set<UUID> = []
    /// Downloads that didn't work, until the next try.
    private var failed: Set<UUID> = []
    var isOn: Bool { choice == true }

    @ObservationIgnored private weak var library: LibraryStore?
    @ObservationIgnored private var api: AuroraAPI?
    @ObservationIgnored private var reader: UUID?
    @ObservationIgnored private var entries: [ShelfEntry] = []
    @ObservationIgnored private var files: CloudFiles?
    @ObservationIgnored private var watch: CloudWatch?
    @ObservationIgnored private var records: [String: CloudRecord] = [:]
    @ObservationIgnored private var recordsRead = false
    /// Files just put in the folder that iCloud hasn't listed yet, and ones just deleted that it still lists.
    @ObservationIgnored private var expected: [String: CloudFile] = [:]
    @ObservationIgnored private var gone: Set<String> = []
    @ObservationIgnored private var downloads: [UUID: Task<LocalBook, Error>] = [:]
    @ObservationIgnored private var soon: Task<Void, Never>?
    @ObservationIgnored private var isAgreeing = false
    @ObservationIgnored private var identityObserver: NSObjectProtocol?
    /// The book in the reader now: it isn't taken away while it is open.
    @ObservationIgnored var openBook: UUID? {
        didSet { if openBook == nil { agreeSoon() } }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private static func choiceKey(_ reader: UUID) -> String { "cloud.books.\(reader.uuidString)" }

    private func savedChoice(of reader: UUID) -> Bool? {
        // An answer from before it was kept per account belongs to whoever is signed in now.
        if let old = defaults.object(forKey: Self.deviceChoiceKey) as? Bool {
            defaults.removeObject(forKey: Self.deviceChoiceKey)
            if defaults.object(forKey: Self.choiceKey(reader)) == nil { defaults.set(old, forKey: Self.choiceKey(reader)) }
        }
        return defaults.object(forKey: Self.choiceKey(reader)) as? Bool
    }

    // MARK: - Starting

    func connect(library: LibraryStore, reader: UUID, api: AuroraAPI?) {
        self.library = library
        self.reader = reader
        self.api = api
        choice = savedChoice(of: reader)
        library.filesChanged = { [weak self] in self?.agreeSoon() }
        noteMissingFiles(library)
        // Another account here may have said yes: what it only had in iCloud isn't for this one.
        if choice == false { letGoOfFolder() }
        if identityObserver == nil {
            // Signed in or out of iCloud, or switched it off for the app, while this was open.
            identityObserver = NotificationCenter.default.addObserver(forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.identityChanged() }
            }
        }
        restart()
    }

    func disconnect(reader: UUID) {
        guard self.reader == reader else { return }
        stopWatching()
        self.reader = nil
        choice = nil
        api = nil
        entries = []
    }

    /// The reader's library loaded again: a link made on another device can be followed once
    /// its book is here.
    func shelfChanged(_ entries: [ShelfEntry]) {
        self.entries = entries
        agreeSoon()
    }

    private func stopWatching() {
        soon?.cancel()
        watch?.stop()
        watch = nil
        files = nil
        listing = nil
        records = [:]
        recordsRead = false
        expected = [:]
        gone = []
    }

    /// A folder standing in for iCloud has nothing to do with who is signed in: a new simulator
    /// says this a moment after it starts, which took the folder away in the middle of a test.
    private func identityChanged() {
        guard watch == nil || watch is CloudContainerWatch else { return }
        restart()
    }

    private func restart() {
        stopWatching()
        guard choice != false, reader != nil else { return }
        guard FileManager.default.ubiquityIdentityToken != nil else {
            availability = .signedOut
            return
        }
        Task {
            // The first call can take a while, and must not be made on the main thread.
            let container = Self.container
            let found = try? await CloudFiles.away { () -> CloudFiles? in
                guard let root = FileManager.default.url(forUbiquityContainerIdentifier: container) else { return nil }
                let files = CloudFiles(root: root)
                try files.prepare()
                return files
            }
            guard watch == nil, reader != nil else { return }
            guard let found else {
                availability = .signedOut
                return
            }
            start(files: found, watch: CloudContainerWatch(root: found.root))
        }
    }

    /// Also how tests and the sample library stand in an ordinary folder for iCloud.
    func start(files: CloudFiles, watch: CloudWatch) {
        self.files = files
        self.watch = watch
        availability = .ready
        watch.onListing = { [weak self] listing in self?.took(listing) }
        watch.start()
    }

    private func took(_ new: CloudListing) {
        expected = expected.filter { path, _ in !new.books.contains { $0.path == path } }
        gone = gone.filter { path in new.books.contains { $0.path == path } }
        var new = new
        new.books = new.books.filter { !gone.contains($0.path) } + expected.values
        guard new != listing else { return }
        let onlyProgress = listing.map { new.records == $0.records && new.books.map(\.withoutProgress) == $0.books.map(\.withoutProgress) } ?? false
        listing = new
        if !onlyProgress { agreeSoon() }
    }

    // MARK: - The question

    /// Whether to ask: there is something to keep, or something waiting, and no answer yet.
    var asks: Bool {
        guard availability == .ready, choice == nil, let listing, let library else { return false }
        return !listing.books.isEmpty || library.books.contains { !$0.isAudio && $0.home == nil }
    }

    /// Yes keeps this device's books in iCloud and brings the others. No, later on, leaves every
    /// file where it is: here if it was downloaded, and in iCloud.
    func choose(_ on: Bool) {
        guard let reader else { return }
        choice = on
        defaults.set(on, forKey: Self.choiceKey(reader))
        if on {
            if watch == nil { restart() } else { agreeSoon(after: .zero) }
        } else {
            for task in downloads.values { task.cancel() }
            stopWatching()
            letGoOfFolder()
        }
    }

    /// The books that are here stay, as this device's own. The ones only in iCloud go.
    private func letGoOfFolder() {
        guard let library else { return }
        for book in library.books where book.cloudPath != nil {
            if book.isAway {
                library.remove(book)
            } else {
                leaveBackup(book, out: false, in: library)
                library.update(book.id) {
                    $0.cloudPath = nil
                    $0.cloudEntryId = nil
                }
            }
        }
    }

    #if DEBUG
    /// As for a reader who was never asked (the sample library), before they connect.
    func forgetChoice(of reader: UUID) {
        defaults.removeObject(forKey: Self.choiceKey(reader))
        defaults.removeObject(forKey: Self.doublesKey)
    }
    #endif

    // MARK: - Agreeing with the folder

    private func agreeSoon(after wait: Duration = .seconds(1)) {
        guard watch != nil else { return }
        soon?.cancel()
        soon = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            await self?.agree()
        }
    }

    /// Brings this device and the folder in step.
    func agree() async {
        guard !isAgreeing else { return agreeSoon() }
        guard let files, let listing, let library, let reader else { return }
        isAgreeing = true
        defer { isAgreeing = false }

        guard let read = try? await CloudFiles.away({ files.readRecords(listing.records) }), self.files?.root == files.root else { return }
        // A record this device just wrote may not be listed yet, so none are dropped.
        for record in read.records { records[record.key] = record }
        recordsRead = read.complete

        // This reader said yes on another device: that was the answer for all of them.
        if choice == nil, records.values.contains(where: { $0.owner == reader && $0.removedAt == nil }) { choose(true) }
        // Until every record is here, a book another device already put in iCloud could go up twice.
        guard isOn, recordsRead else { return }

        let plan = CloudShelf.plan(books: library.books, files: listing.books, records: records, reader: reader, doubles: doubles)
        for (id, path) in plan.settle { library.update(id) { $0.cloudPath = path } }
        for id in plan.remove + plan.forget where id != openBook {
            if let book = library.book(id: id) { library.remove(book) }
        }
        for file in plan.arrive { library.add(LocalBook(away: file, record: CloudShelf.record(for: file, in: records))) }
        if !plan.arrive.isEmpty { PlaceSync.shared.filesArrived() }

        followLinks(library, reader: reader)
        for id in plan.upload {
            guard isOn, self.files?.root == files.root else { return }
            await upload(id, files: files, library: library)
        }
        await writeRecords(library, files: files, reader: reader)
        for book in library.books where book.cloudPath != nil && !book.isAway {
            leaveBackup(book, out: self.listing?.books.contains { $0.path == book.cloudPath && $0.isUploaded } ?? false, in: library)
        }
    }

    private func upload(_ id: UUID, files: CloudFiles, library: LibraryStore) async {
        guard let book = library.book(id: id), book.cloudPath == nil, !book.isAway else { return }
        let local = library.fileURL(for: book)
        let name = CloudShelf.fileName(for: book, ext: local.pathExtension)
        let listed = Dictionary((listing?.books ?? []).map { ($0.path, $0.size) }, uniquingKeysWith: { first, _ in first })
        let stored = try? await CloudFiles.away { try files.store(local, as: name, listed: listed) }
        // Couldn't be written (no space left on the device, say): tried again next time.
        guard let stored else { return }
        guard library.book(id: id) != nil, isOn else {
            // Taken back while it was on its way.
            if listed[stored.path] == nil { try? await CloudFiles.away { try files.remove(stored.path) } }
            return
        }
        expect(stored)
        library.update(id) { $0.cloudPath = stored.path }
    }

    private func expect(_ file: CloudFile) {
        guard listing?.books.contains(where: { $0.path == file.path }) != true else { return }
        expected[file.path] = file
        listing?.books.append(file)
    }

    /// Links made on another device, once the book they lead to is in this one's library.
    private func followLinks(_ library: LibraryStore, reader: UUID) {
        for book in library.books where book.cloudPath != nil {
            guard let key = book.cloudKey, let record = records[key], record.removedAt == nil, record.isFor(reader) else { continue }
            switch CloudShelf.linkChange(book, record: record, reader: reader) {
            case .none:
                if book.cloudEntryId != record.entryId { library.update(book.id) { $0.cloudEntryId = record.entryId } }
            case .tell:
                break
            case .follow(let entryId?):
                guard let entry = entries.first(where: { $0.id == entryId }), !library.taken(like: book).contains(entryId) else { continue }
                library.link(book.id, to: entry, api: api)
                library.update(book.id) { $0.cloudEntryId = entryId }
            case .follow(nil):
                library.update(book.id) {
                    $0.shelfEntryId = nil
                    $0.auroraBookId = nil
                    $0.cloudEntryId = nil
                }
            }
        }
    }

    /// Writes the records that no longer say what is true here.
    private func writeRecords(_ library: LibraryStore, files: CloudFiles, reader: UUID) async {
        for book in library.books {
            guard let path = book.cloudPath, let key = book.cloudKey, let size = listing?.books.first(where: { $0.path == path })?.size else { continue }
            let old = records[key]
            // Someone else's link stays theirs; a link waiting to be followed isn't overwritten.
            if let old, old.removedAt == nil {
                guard old.isFor(reader) else { continue }
                if case .follow = CloudShelf.linkChange(book, record: old, reader: reader) { continue }
            }
            // Removed on another device, and the word of it came before the file went: writing a
            // new record now would take that back, and the book would stay here.
            if let old, old.isRemoval(of: book, reader: reader) { continue }
            // Not downloaded: this device knows no more about the file than the record does.
            if book.isAway, old == nil { continue }
            guard var new = CloudRecord(book, size: size, owner: reader) else { continue }
            if let old, old.removedAt == nil {
                // Only what changed here: two devices that read a file's title differently (an
                // older version of the app, say) would otherwise correct each other for ever.
                new = old
                new.owner = reader
                new.entryId = book.shelfEntryId
                new.bookId = book.auroraBookId
                if listing?.books.contains(where: { $0.path == old.path }) != true {
                    new.path = path
                    new.size = size
                }
            }
            guard new != old else { continue }
            let record = new
            guard (try? await CloudFiles.away({ try files.write(record) })) != nil else { continue }
            if let removal = records[key], removal.removedAt != nil, removal != old {
                // Removed here while this was being written, which may have been over the word of it.
                try? await CloudFiles.away { try files.write(removal) }
                continue
            }
            records[key] = record
            library.update(book.id) { $0.cloudEntryId = record.entryId }
        }
    }

    /// A book iCloud has needn't also be in the device's backup, which counts toward the same storage.
    private func leaveBackup(_ book: LocalBook, out: Bool, in library: LibraryStore) {
        guard !book.isAway, (book.skipsBackup ?? false) != out else { return }
        var url = library.fileURL(for: book)
        var values = URLResourceValues()
        values.isExcludedFromBackup = out
        guard (try? url.setResourceValues(values)) != nil else { return }
        library.update(book.id) { $0.skipsBackup = out ? true : nil }
    }

    /// After a new phone is set up from a backup, the books iCloud has are listed without their files.
    private func noteMissingFiles(_ library: LibraryStore) {
        for book in library.books where book.cloudPath != nil && !book.isAway {
            if !FileManager.default.fileExists(atPath: library.fileURL(for: book).path) { library.letGoOfFile(book.id) }
        }
    }

    private var doubles: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.doublesKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.doublesKey) }
    }

    // MARK: - One book

    /// Whether removing a book also deletes its file from iCloud, and with it from every device.
    func removesEverywhere(_ book: LocalBook) -> Bool { isOn && files != nil && file(of: book) != nil }

    /// Removes a book's file: from iCloud and every device when it is kept there, else from this one.
    func remove(_ book: LocalBook, from library: LibraryStore) {
        if removesEverywhere(book) { removeEverywhere(book) } else { library.remove(book) }
    }

    func mark(for book: LocalBook) -> Mark? {
        guard isOn, !book.isAudio, book.home == nil else { return nil }
        if downloading.contains(book.id) { return .downloading(file(of: book)?.downloaded) }
        if book.isAway { return failed.contains(book.id) ? .failed : .inCloudOnly }
        guard availability == .ready, listing != nil else { return nil }
        guard let file = file(of: book) else { return book.cloudPath == nil ? .uploading : .onlyHere }
        if file.isTurnedAway { return .noRoom }
        return file.isUploaded ? .inCloud : .uploading
    }

    private func file(of book: LocalBook) -> CloudFile? {
        book.cloudPath.flatMap { path in listing?.books.first { $0.path == path } }
    }

    /// Books iCloud has no room for.
    var turnedAway: Int { listing?.books.filter(\.isTurnedAway).count ?? 0 }

    enum DownloadProblem: LocalizedError {
        case signedOut

        var errorDescription: String? {
            "This book is in your iCloud. To download it, open the Settings app, sign in to iCloud and turn on iCloud Drive for Book Worms."
        }
    }

    /// Brings a book's file down and returns the book, ready to open.
    func download(_ id: UUID) async throws -> LocalBook {
        if let running = downloads[id] { return try await running.value }
        guard let library, let book = library.book(id: id) else { throw CloudFiles.Problem.notDownloaded }
        guard book.isAway else { return book }
        // Tapped right after the app opened: iCloud may still be answering.
        for _ in 0 ..< 50 where files == nil && availability == .unknown && isOn { try await Task.sleep(for: .milliseconds(200)) }
        guard let files, let path = book.cloudPath else { throw DownloadProblem.signedOut }
        let known = file(of: book).map { CloudShelf.record(for: $0, in: records) != nil } ?? false
        let coordinator = NSFileCoordinator()
        let task = Task { () -> LocalBook in
            let holding = FileManager.default.temporaryDirectory.appendingPathComponent("cloud-\(id.uuidString)", isDirectory: true)
            try? FileManager.default.removeItem(at: holding)
            try FileManager.default.createDirectory(at: holding, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: holding) }
            let staged = holding.appendingPathComponent((path as NSString).lastPathComponent)
            try await CloudFiles.away(at: .userInitiated) { try files.take(path, to: staged, with: coordinator) }
            try Task.checkCancellation()
            return try await arrived(staged, for: book, known: known, library: library)
        }
        downloads[id] = task
        downloading.insert(id)
        failed.remove(id)
        defer {
            downloads[id] = nil
            downloading.remove(id)
        }
        do {
            return try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
                coordinator.cancel()
            }
        } catch {
            // Closed before it was here: nothing went wrong.
            if !task.isCancelled { failed.insert(id) }
            throw error
        }
    }

    private func arrived(_ staged: URL, for book: LocalBook, known: Bool, library: LibraryStore) async throws -> LocalBook {
        switch try await BookImporter.importBook(from: staged, into: library, filling: .init(id: book.id, known: known)) {
        case .added(let file):
            // Surely a book you track already, as when a file is added by hand (FileMatch).
            if !file.isLinked, let entry = FileMatch.entry(for: file, in: entries, taken: library.taken(like: file)) {
                library.link(file.id, to: entry, api: api)
            }
            return library.book(id: file.id) ?? file
        case .alreadyInLibrary(let own):
            // A second copy of a book that is here: one row is enough.
            if own.cloudPath == nil, let path = book.cloudPath {
                library.update(own.id) { $0.cloudPath = path }
            } else if let path = book.cloudPath {
                doubles.insert(path)
            }
            library.remove(book)
            return library.book(id: own.id) ?? own
        }
    }

    /// Lends one of the folder's files to `use`, for the reader's own computer to have a copy. One
    /// that wasn't on this device comes down for it, and doesn't stay.
    func withCopy(of file: CloudFile, _ use: (URL) async throws -> Void) async throws {
        guard let files else { throw CloudFiles.Problem.notDownloaded }
        try PlaceFiles.makeRoom(for: file.size)
        let holding = FileManager.default.temporaryDirectory.appendingPathComponent("copy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: holding, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: holding) }
        let copy = holding.appendingPathComponent(file.name)
        let coordinator = NSFileCoordinator()
        try await withTaskCancellationHandler {
            try await CloudFiles.away { try files.take(file.path, to: copy, with: coordinator) }
        } onCancel: {
            coordinator.cancel()
        }
        if !file.isDownloaded { try? await CloudFiles.away { files.evict(file.path) } }
        try Task.checkCancellation()
        try await use(copy)
    }

    /// Frees the space a book takes here. It stays in iCloud and in your library.
    func removeDownload(_ book: LocalBook) {
        guard let library, mark(for: book) == .inCloud, let path = book.cloudPath else { return }
        library.letGoOfFile(book.id)
        if let files { Task { try? await CloudFiles.away { files.evict(path) } } }
    }

    /// Deletes a book's file from iCloud and from every device.
    private func removeEverywhere(_ book: LocalBook) {
        guard let library, let files, let path = book.cloudPath else { return }
        var record = book.cloudKey.flatMap { records[$0] }
        if record == nil, let reader { record = CloudRecord(book, size: file(of: book)?.size ?? 0, owner: reader) }
        record?.removedAt = Date()
        if let record { records[record.key] = record }
        gone.insert(path)
        expected[path] = nil
        listing?.books.removeAll { $0.path == path }
        library.remove(book)
        let last = record
        Task {
            try? await CloudFiles.away(at: .userInitiated) {
                // The word goes first, so no device takes the missing file for one deleted by hand.
                if let last { try? files.write(last) }
                try files.remove(path)
            }
        }
    }

    /// Puts a book back in iCloud that was deleted from the folder.
    func keep(_ book: LocalBook) {
        library?.update(book.id) { $0.cloudPath = nil }
        agreeSoon(after: .zero)
    }

    /// A file added a moment ago that turned out to be the wrong one.
    func takeBack(_ book: LocalBook, from library: LibraryStore) {
        remove(library.book(id: book.id) ?? book, from: library)
    }
}

/// iCloud as one of the reader's places (`BookPlaces`).
extension CloudLibrary: BookPlace {
    var key: PlaceKey { .iCloud }
    var name: String { "iCloud" }

    var reach: PlaceReach {
        switch availability {
        case .unknown: .unknown
        case .signedOut: .away(.signedOut)
        case .ready: listing == nil ? .unknown : .ready
        }
    }

    var books: [PlaceBook] {
        (listing?.books ?? []).map { file in
            PlaceBook(id: PlaceKey.iCloud.ref(file.path), title: (file.name as NSString).deletingPathExtension,
                      format: file.ext == "epub" ? .ebook : .comic, size: file.size, isAtHand: file.isDownloaded)
        }
    }

    func refresh() async { await agree() }

    func copy(of book: PlaceBook, in library: LibraryStore) -> LocalBook? {
        library.books.first { $0.cloudPath == book.inside }
    }

    func bring(_ book: PlaceBook, into library: LibraryStore, progress: @escaping @MainActor (Double) -> Void) async throws -> LocalBook {
        guard let known = copy(of: book, in: library) else { throw CloudFiles.Problem.notDownloaded }
        return try await download(known.id)
    }

    func disconnect() { choose(false) }
}
