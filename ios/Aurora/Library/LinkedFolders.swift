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
        case .cannotOpen: "Book Worms can't open that folder any more. Remove it and add it again."
        case .fileMissing: "That file couldn't be downloaded. Check your connection and try again."
        }
    }
}

/// The folders the reader has linked, what's in them, and copying files in on demand.
@MainActor
@Observable
final class LinkedFolderStore {
    private(set) var folders: [LinkedFolder] = []
    private(set) var files: [UUID: [FolderFile]] = [:]
    /// Folders whose listing couldn't be read (moved, deleted, or access lost).
    private(set) var unreachable: Set<UUID> = []
    /// Files being downloaded and copied in right now.
    private(set) var importing: Set<String> = []
    /// Folders with a "Download all" running.
    private(set) var downloadingAll: Set<UUID> = []
    private(set) var isScanning = false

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

    /// Links a folder picked in Files. Picking the same folder again just rescans it.
    func add(_ url: URL) async throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? url.bookmarkData() else { throw LinkedFolderError.cannotOpen }
        let path = url.standardizedFileURL.path
        if let index = folders.firstIndex(where: { Self.resolve($0)?.standardizedFileURL.path == path }) {
            folders[index].bookmark = bookmark
        } else {
            folders.append(LinkedFolder(id: UUID(), name: url.lastPathComponent, bookmark: bookmark))
        }
        save()
        await rescan()
    }

    func remove(_ folder: LinkedFolder) {
        folders.removeAll { $0.id == folder.id }
        files[folder.id] = nil
        unreachable.remove(folder.id)
        downloadingAll.remove(folder.id)
        save()
    }

    private nonisolated static func resolve(_ folder: LinkedFolder) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: folder.bookmark, bookmarkDataIsStale: &stale)
    }

    /// Reads every folder again, so files added since last time show up.
    func rescan() async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        for folder in folders {
            let listing: [FolderFile]? = await Task.detached(priority: .userInitiated) {
                guard let root = Self.resolve(folder) else { return nil }
                let scoped = root.startAccessingSecurityScopedResource()
                defer { if scoped { root.stopAccessingSecurityScopedResource() } }
                guard (try? root.checkResourceIsReachable()) == true else { return nil }
                return FolderScan.files(in: root, folderId: folder.id)
            }.value
            guard folders.contains(where: { $0.id == folder.id }) else { continue }
            if let listing {
                files[folder.id] = listing
                unreachable.remove(folder.id)
            } else {
                unreachable.insert(folder.id)
            }
        }
    }

    /// The copy of `file` already on this phone, if it's been opened before.
    func book(for file: FolderFile, in library: LibraryStore) -> LocalBook? {
        library.books.first { $0.sourceKey == file.id }
    }

    /// Downloads the file from iCloud if needed, copies it into the app's library, and
    /// returns the book. Opening it again later uses the copy.
    @discardableResult
    func bring(_ file: FolderFile, into library: LibraryStore) async throws -> LocalBook {
        if let existing = book(for: file, in: library) { return existing }
        guard let folder = folders.first(where: { $0.id == file.folderId }) else { throw LinkedFolderError.cannotOpen }
        importing.insert(file.id)
        defer { importing.remove(file.id) }

        // Waits for iCloud, then takes a private copy the importer can read at leisure.
        let staged: URL = try await Task.detached(priority: .userInitiated) {
            guard let root = Self.resolve(folder) else { throw LinkedFolderError.cannotOpen }
            let scoped = root.startAccessingSecurityScopedResource()
            defer { if scoped { root.stopAccessingSecurityScopedResource() } }
            let source = root.appendingPathComponent(file.relativePath)
            let holding = FileManager.default.temporaryDirectory.appendingPathComponent("folder-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: holding, withIntermediateDirectories: true)
            let destination = holding.appendingPathComponent(file.fileName)
            var coordinationError: NSError?
            var copyError: Error?
            NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readable in
                do { try FileManager.default.copyItem(at: readable, to: destination) } catch { copyError = error }
            }
            if coordinationError != nil || copyError != nil || !FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: holding)
                throw LinkedFolderError.fileMissing
            }
            return destination
        }.value
        defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }

        let book: LocalBook
        switch try await BookImporter.importBook(from: staged, into: library) {
        case .added(let added): book = added
        case .alreadyInLibrary(let existing): book = existing
        }
        library.update(book.id) { $0.sourceKey = file.id }
        return library.book(id: book.id) ?? book
    }

    /// Copies in everything in the folder that isn't on the phone yet, one at a time.
    /// Files that fail are skipped; returns how many did.
    @discardableResult
    func downloadAll(_ folder: LinkedFolder, into library: LibraryStore) async -> Int {
        guard !downloadingAll.contains(folder.id) else { return 0 }
        downloadingAll.insert(folder.id)
        defer { downloadingAll.remove(folder.id) }
        var failed = 0
        for file in files[folder.id] ?? [] where book(for: file, in: library) == nil {
            // "Stop", or the folder was removed.
            guard downloadingAll.contains(folder.id) else { break }
            do { try await bring(file, into: library) } catch { failed += 1 }
        }
        return failed
    }

    func stopDownloadingAll(_ folder: LinkedFolder) {
        downloadingAll.remove(folder.id)
    }
}
