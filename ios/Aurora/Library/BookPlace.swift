import Foundation
import Observation

/// One place the reader keeps books: their iCloud, a folder in Files, their home server.
///
/// It answers four things: which books are there, whether it can be reached now, how to bring one
/// here, and how to let go of it. Everything else (which books are here already, progress,
/// download all, what a book's menu offers, joining the books they track) is done once for all of
/// them by `BookPlaces`, so a new place is one more type that conforms to this and nothing more.
///
/// All but one are the reader's own. `LoanPlace` has the clubmates' books they took offline: those
/// go again when their days are over, so nothing keeps them (`LocalBook.isBorrowed`).
@MainActor
protocol BookPlace {
    var key: PlaceKey { get }
    /// "iCloud", the folder's own name, "Home server".
    var name: String { get }
    var reach: PlaceReach { get }
    /// What it had when it last answered.
    var books: [PlaceBook] { get }
    /// Asks it again.
    func refresh() async
    /// The library's own row for a book here, downloaded or not. Nil when there is none yet.
    func copy(of book: PlaceBook, in library: LibraryStore) -> LocalBook?
    /// Brings a book's file to this device and into the library. `progress` is 0 to 1.
    func bring(_ book: PlaceBook, into library: LibraryStore, progress: @escaping @MainActor (Double) -> Void) async throws -> LocalBook
    /// Its cover, where the place has one to give, about this wide.
    func cover(of book: PlaceBook, width: Int) async -> Data?
    /// Lets go of the place. What it holds isn't touched, nor is what was brought here.
    func disconnect()
}

/// A place whose files are fetched and then read by `BookImporter`, which is all of them but
/// iCloud (that one also keeps the reader's links in step, `CloudLibrary`).
@MainActor
protocol FetchingPlace: BookPlace {
    /// Gets a book's file, or an audiobook's files in playing order, into `folder`. What an
    /// earlier try left there may be used again.
    func fetch(_ book: PlaceBook, into folder: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> FetchedBook
}

struct FetchedBook {
    var files: [URL]
    /// The place's own chapter list, when it has a better one than the files.
    var chapters: [AudioMark] = []
}

enum PlaceProblem: LocalizedError {
    case disconnected, noRoom(Int64)

    var errorDescription: String? {
        switch self {
        case .disconnected: "The place this book is in isn't connected any more. Connect it again in Settings, under Where your books live."
        case .noRoom(let bytes): "There isn't enough room on this device. This book needs \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))."
        }
    }
}

extension BookPlace {
    func copy(of book: PlaceBook, in library: LibraryStore) -> LocalBook? {
        library.books.first { $0.sourceKey == book.id }
    }

    func cover(of book: PlaceBook, width: Int) async -> Data? { nil }
}

extension FetchingPlace {
    func bring(_ book: PlaceBook, into library: LibraryStore, progress: @escaping @MainActor (Double) -> Void) async throws -> LocalBook {
        try PlaceFiles.makeRoom(for: book.size)
        let folder = try PlaceFiles.holding(for: book.id)
        let fetched = try await fetch(book, into: folder, progress: progress)
        try Task.checkCancellation()
        // Kept until it has been read: a try that fails halfway goes on from there next time.
        defer { PlaceFiles.clear(book.id) }

        let waiting = library.books.first { $0.sourceKey == book.id && $0.isAway }
        switch try await BookImporter.importBook(from: fetched.files, into: library, filling: waiting.map { .init(id: $0.id, known: true) }) {
        case .added(let file):
            library.update(file.id) {
                $0.sourceKey = book.id
                // Its catalog is the reader's own work, and says more than most files do.
                if book.isCataloged {
                    $0.title = book.title
                    if !book.authors.isEmpty { $0.authors = book.authors }
                    $0.isbn13 = $0.isbn13 ?? book.isbn13
                    if !book.narrators.isEmpty { $0.audio?.narrators = book.narrators }
                }
                if fetched.chapters.count > 1 { $0.audio?.chapters = fetched.chapters }
            }
            return library.book(id: file.id) ?? file
        case .alreadyInLibrary(let own):
            // The reader's own copy, which must not go back with the borrowed one.
            if key.kind == .loan {
                if let waiting { library.remove(waiting) }
                return own
            }
            library.update(own.id) { $0.sourceKey = book.id }
            // It had joined a book by itself, and the same file was here all along.
            if let waiting, waiting.id != own.id {
                if !own.isLinked, waiting.isLinked { library.update(own.id) { $0.takeLink(of: waiting) } }
                library.remove(waiting)
            }
            return library.book(id: own.id) ?? own
        }
    }
}

/// Where files wait between their place and the library.
enum PlaceFiles {
    static let root = FileManager.default.temporaryDirectory.appendingPathComponent("places", isDirectory: true)

    static func folder(for ref: String) -> URL {
        root.appendingPathComponent(CloudFiles.recordName(for: ref), isDirectory: true)
    }

    static func holding(for ref: String) throws -> URL {
        let folder = folder(for: ref)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// One of the files a book is made of.
    struct Part {
        var file: URL
        /// Nil when the place doesn't say.
        var size: Int64?
        var get: (_ progress: @escaping @Sendable (Double) -> Void) async throws -> Void
    }

    /// Gets a book's files one after the other. One that is here from a try that stopped halfway
    /// isn't fetched again.
    @MainActor
    static func gather(_ parts: [Part], progress: @escaping @MainActor (Double) -> Void) async throws {
        try makeRoom(for: parts.reduce(0) { $0 + ($1.size ?? 0) })
        let sizes = parts.map { Double(max(1, $0.size ?? 1)) }
        let total = sizes.reduce(0, +)
        var done = 0.0
        for (part, size) in zip(parts, sizes) {
            let before = done
            if part.size == nil || CloudFiles.size(of: part.file) != part.size {
                try await part.get { share in
                    Task { @MainActor in progress((before + share * size) / total) }
                }
            }
            try Task.checkCancellation()
            done += size
            progress(done / total)
        }
    }

    static func clear(_ ref: String) { try? FileManager.default.removeItem(at: folder(for: ref)) }

    /// The file is copied once more as it goes into the library; on an iPhone a copy on the same
    /// disk takes no space of its own.
    static func makeRoom(for bytes: Int64) throws {
        guard bytes > 0,
              let free = try? root.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
              free > 0, free < bytes + 100_000_000 else { return }
        throw PlaceProblem.noRoom(bytes)
    }
}
