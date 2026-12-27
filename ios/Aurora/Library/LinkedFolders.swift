import Foundation
import Observation
import ReaderKit

/// A folder in iCloud Drive or Files the reader pointed the app at. Its books show up in
/// the app; a file is copied onto the phone the first time it's opened.
struct LinkedFolder: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    /// Lets the app back into the folder on later launches.
    var bookmark: Data
}

/// A book file found in a linked folder.
struct FolderFile: Identifiable, Hashable, Sendable {
    let folderId: UUID
    /// Path inside the folder, with the file's real name.
    let relativePath: String
    let size: Int64
    /// False while the file is still only in iCloud.
    let isDownloaded: Bool

    var id: String { "\(folderId.uuidString)/\(relativePath)" }
    var fileName: String { (relativePath as NSString).lastPathComponent }

    /// "Saga #12" for a comic file, the file's name for a book.
    var title: String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if ext == "epub" { return (fileName as NSString).deletingPathExtension }
        return ComicName(parsing: fileName).title
    }
}

/// Reading a folder's listing: which files are books, and what they're really called.
enum FolderScan {
    static let bookExtensions: Set<String> = ComicFormat.fileExtensions.union(["epub"])

    /// A file that hasn't been downloaded from iCloud can be listed as a hidden
    /// placeholder, ".Saga 012.cbz.icloud": this is the name it will have.
    static func realName(_ listed: String) -> String {
        guard listed.hasPrefix("."), listed.lowercased().hasSuffix(".icloud") else { return listed }
        return String(listed.dropFirst().dropLast(".icloud".count))
    }

    static func isPlaceholder(_ listed: String) -> Bool { realName(listed) != listed }

    /// EPUBs and comics, skipping hidden files and the copies macOS leaves in archives.
    static func isBook(_ listed: String) -> Bool {
        let name = realName(listed)
        guard !name.hasPrefix(".") else { return false }
        return bookExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// In reading order: folders and issues the way Files sorts them ("2" before "10").
    static func sorted(_ files: [FolderFile]) -> [FolderFile] {
        files.sorted { ComicPageOrder.naturalLess($0.relativePath, $1.relativePath) }
    }

    /// Everything under `root` that's a book. Call with access to the folder open.
    static func files(in root: URL, folderId: UUID, limit: Int = 5000) -> [FolderFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants]) else { return [] }
        let rootPath = root.standardizedFileURL.path
        var found: [FolderFile] = []
        for case let url as URL in walker {
            let listed = url.lastPathComponent
            guard isBook(listed) else { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile ?? true else { continue }
            let directory = url.deletingLastPathComponent().standardizedFileURL.path
            let inFolder = directory.hasPrefix(rootPath) ? String(directory.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")) : ""
            let name = realName(listed)
            let waiting = isPlaceholder(listed) || values?.ubiquitousItemDownloadingStatus == .notDownloaded
            found.append(FolderFile(
                folderId: folderId,
                relativePath: inFolder.isEmpty ? name : "\(inFolder)/\(name)",
                size: Int64(values?.fileSize ?? 0),
                isDownloaded: !waiting
            ))
            if found.count >= limit { break }
        }
        return sorted(found)
    }
}

enum LinkedFolderError: LocalizedError {
    case cannotOpen
    case fileMissing

    var errorDescription: String? {
        switch self {
        case .cannotOpen: "Book Worms can't open that folder any more. Disconnect it and choose it again."
        case .fileMissing: "That file couldn't be downloaded. Check your connection and try again."
        }
    }
}

/// The folders the reader has linked and what's in them. Each is a place (`FolderPlace`); bringing
/// its books here is `BookPlaces`' work, as for every place.
@MainActor
@Observable
final class LinkedFolderStore {
    private(set) var folders: [LinkedFolder] = []
    /// What was in each when it was last read.
    private(set) var books: [UUID: [PlaceBook]] = [:]
    /// Folders whose listing couldn't be read (moved, deleted, or access lost).
    private(set) var unreachable: Set<UUID> = []
    @ObservationIgnored private var scanning: Set<UUID> = []

    private static let indexURL = LibraryStore.rootDirectory.appendingPathComponent("folders.json")

    init() {
        if let data = try? Data(contentsOf: Self.indexURL) {
            folders = (try? JSONDecoder().decode([LinkedFolder].self, from: data)) ?? []
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        try? data.write(to: Self.indexURL, options: [.atomic])
    }

    var places: [FolderPlace] { folders.map { FolderPlace(folder: $0, store: self) } }

    /// Links a folder picked in Files. Picking the same folder again just rescans it.
    @discardableResult
    func add(_ url: URL) async throws -> PlaceKey {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? url.bookmarkData() else { throw LinkedFolderError.cannotOpen }
        let path = url.standardizedFileURL.path
        let folder: LinkedFolder
        if let index = folders.firstIndex(where: { Self.resolve($0)?.standardizedFileURL.path == path }) {
            folders[index].bookmark = bookmark
            folder = folders[index]
        } else {
            folder = LinkedFolder(id: UUID(), name: url.lastPathComponent, bookmark: bookmark)
            folders.append(folder)
        }
        save()
        await rescan(folder)
        return PlaceKey(kind: .folder, id: folder.id)
    }

    func remove(_ folder: LinkedFolder) {
        folders.removeAll { $0.id == folder.id }
        books[folder.id] = nil
        unreachable.remove(folder.id)
        save()
    }

    private nonisolated static func resolve(_ folder: LinkedFolder) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: folder.bookmark, bookmarkDataIsStale: &stale)
    }

    /// Reads a folder again, so files added since last time show up.
    func rescan(_ folder: LinkedFolder) async {
        guard scanning.insert(folder.id).inserted else { return }
        defer { scanning.remove(folder.id) }
        let listing: [FolderFile]? = await Task.detached(priority: .userInitiated) {
            guard let root = Self.resolve(folder) else { return nil }
            let scoped = root.startAccessingSecurityScopedResource()
            defer { if scoped { root.stopAccessingSecurityScopedResource() } }
            guard (try? root.checkResourceIsReachable()) == true else { return nil }
            return FolderScan.files(in: root, folderId: folder.id)
        }.value
        guard folders.contains(where: { $0.id == folder.id }) else { return }
        if let listing {
            books[folder.id] = listing.map(PlaceBook.init)
            unreachable.remove(folder.id)
        } else {
            unreachable.insert(folder.id)
        }
    }

    /// Waits for the folder's own service (iCloud Drive, say), then takes a private copy the
    /// importer can read at leisure.
    func take(_ path: String, from folder: LinkedFolder, into holding: URL) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            guard let root = Self.resolve(folder) else { throw LinkedFolderError.cannotOpen }
            let scoped = root.startAccessingSecurityScopedResource()
            defer { if scoped { root.stopAccessingSecurityScopedResource() } }
            let destination = holding.appendingPathComponent((path as NSString).lastPathComponent)
            try? FileManager.default.removeItem(at: destination)
            var coordinationError: NSError?
            var copyError: Error?
            NSFileCoordinator().coordinate(readingItemAt: root.appendingPathComponent(path), options: [], error: &coordinationError) { readable in
                do { try FileManager.default.copyItem(at: readable, to: destination) } catch { copyError = error }
            }
            guard coordinationError == nil, copyError == nil, FileManager.default.fileExists(atPath: destination.path) else { throw LinkedFolderError.fileMissing }
            return destination
        }.value
    }
}

/// One linked folder as a place (`BookPlace`).
struct FolderPlace: FetchingPlace {
    let folder: LinkedFolder
    let store: LinkedFolderStore

    var key: PlaceKey { PlaceKey(kind: .folder, id: folder.id) }
    var name: String { folder.name }
    var reach: PlaceReach {
        if store.unreachable.contains(folder.id) { return .away(.missing) }
        return store.books[folder.id] == nil ? .unknown : .ready
    }
    var books: [PlaceBook] { store.books[folder.id] ?? [] }

    func refresh() async { await store.rescan(folder) }

    func fetch(_ book: PlaceBook, into holding: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> FetchedBook {
        FetchedBook(files: [try await store.take(book.inside, from: folder, into: holding)])
    }

    func disconnect() { store.remove(folder) }
}

extension PlaceBook {
    init(_ file: FolderFile) {
        self.init(id: PlaceKey(kind: .folder, id: file.folderId).ref(file.relativePath), title: file.title,
                  format: (file.fileName as NSString).pathExtension.lowercased() == "epub" ? .ebook : .comic,
                  size: file.size, isAtHand: file.isDownloaded)
    }
}
