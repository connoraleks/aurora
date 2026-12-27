import Foundation
import ReaderKit
import UIKit
import UniformTypeIdentifiers

enum PublicationError: LocalizedError {
    case cannotOpen(String)
    case protected
    case unsupported
    case comicLocked
    case noPages

    var errorDescription: String? {
        switch self {
        case .cannotOpen(let detail):
            return "This book couldn't be opened. \(detail)"
        case .protected:
            return "This book is DRM-protected (for example from Kindle or Apple Books), so it can't be opened here. You can still log your progress in Book Worms."
        case .unsupported:
            return "Book Worms reads EPUB books and comics (CBZ, CBR and PDF), and plays audiobooks (M4B, M4A and MP3)."
        case .comicLocked:
            return "This file is password-protected, so it can't be opened here."
        case .noPages:
            return "No pages were found in this file."
        }
    }

    /// Maps the engine's errors onto the wording readers see.
    static func from(_ error: Error) -> Error {
        if let comic = error as? ComicImportError {
            switch comic {
            case .encrypted: return PublicationError.comicLocked
            case .noPages: return PublicationError.noPages
            case .unreadable: return PublicationError.cannotOpen("The file may be damaged.")
            }
        }
        guard let epub = error as? EPUBError else { return error }
        switch epub {
        case .protected: return PublicationError.protected
        case .notAZip, .missingContainer, .missingPackage: return PublicationError.unsupported
        case .malformedChapter: return PublicationError.cannotOpen(epub.localizedDescription)
        }
    }
}

/// Copies a picked EPUB or comic into the app's private library and reads its metadata.
/// Audiobooks go to `AudiobookImporter`.
@MainActor
enum BookImporter {
    enum ImportResult {
        case added(LocalBook)
        case alreadyInLibrary(LocalBook)
    }

    /// - Parameter waiting: a book that was only in one of the reader's places, whose file `source` is.
    static func importBook(from source: URL, into library: LibraryStore, filling waiting: Waiting? = nil) async throws -> ImportResult {
        defer { clearInbox([source]) }
        if AudiobookImporter.isAudiobook(source) { return try await AudiobookImporter.importAudiobook(from: [source], into: library, filling: waiting) }
        if isFolder(source) { throw AudiobookImportError.noAudio }
        if isComic(source) { return try await importComic(from: source, into: library, filling: waiting) }
        let id = UUID()
        let fileName = "\(id.uuidString).epub"
        let destination = LibraryStore.booksDirectory.appendingPathComponent(fileName)

        // Files from the document picker or "Open in" are security-scoped.
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        do {
            try await Task.detached(priority: .userInitiated) { try AudiobookImporter.copy(source, to: destination) }.value
            let document = try await BookOpener.open(destination)
            let metadata = document.metadata
            let title = metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
                ?? source.deletingPathExtension().lastPathComponent
            let identifier = metadata.identifier

            let existing = library.existing(identifier: identifier, title: title, besides: waiting?.id)
            // Not downloaded yet: the reader just handed over the same file. A home server's book
            // doesn't say which file it is, and goes by its title.
            let handedOver = waiting == nil && existing?.isAway == true
                && ((identifier != nil && existing?.identifier == identifier) || (existing?.home != nil && existing?.identifier == nil))
            if let existing, !handedOver {
                try? FileManager.default.removeItem(at: destination)
                return .alreadyInLibrary(existing)
            }

            var coverFileName: String?
            if let coverData = document.coverImageData(),
               let image = UIImage(data: coverData),
               let data = image.jpegData(compressionQuality: 0.8)
            {
                let name = "\(id.uuidString).jpg"
                if (try? data.write(to: LibraryStore.coversDirectory.appendingPathComponent(name))) != nil {
                    coverFileName = name
                }
            }

            let book = LocalBook(
                id: id,
                fileName: fileName,
                title: title,
                authors: metadata.authors.filter { !$0.isEmpty },
                identifier: identifier,
                isbn13: ISBN.isbn13(from: identifier),
                coverFileName: coverFileName,
                addedAt: Date(),
                bookKey: document.bookKey
            )
            if handedOver, let existing {
                library.fill(existing.id, with: book, known: true)
                return .alreadyInLibrary(library.book(id: existing.id) ?? existing)
            }
            return finish(book, in: library, filling: waiting)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }
}

extension BookImporter {
    /// A book that is only in one of the reader's places, about to get its file.
    struct Waiting {
        let id: UUID
        /// What the place says of the book stands (see `LocalBook.arrived`).
        let known: Bool
    }

    /// Adds the book, or gives a book that was waiting for its file what was read from it.
    static func finish(_ book: LocalBook, in library: LibraryStore, filling waiting: Waiting?) -> ImportResult {
        guard let waiting, library.book(id: waiting.id) != nil else {
            library.add(book)
            return .added(book)
        }
        library.fill(waiting.id, with: book, known: waiting.known)
        return .added(library.book(id: waiting.id) ?? book)
    }

    /// What the file picker offers: EPUBs, comic archives and PDFs, and audiobooks: audio
    /// files, or the folder that holds a book's parts.
    static var contentTypes: [UTType] {
        var types: [UTType] = [.epub, .pdf, .audio, .folder]
        for ext in ["cbz", "cbr", "m4b"] {
            types.append(UTType(filenameExtension: ext) ?? .data)
        }
        return types
    }

    /// What was picked, as the books to import. An M4B is a whole audiobook; MP3s (or
    /// M4As) picked together are the parts of one, in name order.
    static func books(in picked: [URL]) -> [[URL]] {
        let parts = picked.filter { AudioFiles.isAudio($0) && $0.pathExtension.lowercased() != "m4b" }
        var books = picked.filter { !parts.contains($0) }.map { [$0] }
        if !parts.isEmpty { books.append(parts) }
        return books
    }

    /// Imports one book: a single file or folder, or the audio files that make up an audiobook.
    static func importBook(from sources: [URL], into library: LibraryStore, filling waiting: Waiting? = nil) async throws -> ImportResult {
        if sources.count == 1, let source = sources.first { return try await importBook(from: source, into: library, filling: waiting) }
        defer { clearInbox(sources) }
        return try await AudiobookImporter.importAudiobook(from: sources, into: library, filling: waiting)
    }

    /// Book Worms in the share sheet is handed a copy of its own. The Library has its copy by
    /// now, and nothing else would ever delete this one.
    private static func clearInbox(_ sources: [URL]) {
        for source in sources where isInboxCopy(source) {
            try? FileManager.default.removeItem(at: source)
        }
    }

    /// Whether a file is a copy iOS made for this app, in the app's own Inbox. Anything else
    /// is the reader's own file, opened where it is ("Open With" in Files), even when it sits
    /// in a folder of theirs called Inbox: that one is never touched.
    nonisolated static func isInboxCopy(_ url: URL, home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> Bool {
        let own = home.resolvingSymlinksInPath().pathComponents
        let path = url.resolvingSymlinksInPath().pathComponents
        guard path.count > own.count + 2, Array(path.prefix(own.count)) == own else { return false }
        let inside = path.dropFirst(own.count)
        guard let top = inside.first, let folder = inside.dropFirst().first else { return false }
        // Documents/Inbox, or tmp/<app id>-Inbox.
        return (top == "Documents" && folder == "Inbox") || (top == "tmp" && folder.hasSuffix("-Inbox"))
    }

    static func isFolder(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// Comic archives and PDFs go to the comic reader; anything else is tried as an EPUB.
    static func isComic(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "epub" { return false }
        if ComicFormat.fileExtensions.contains(ext) || ext == "zip" || ext == "rar" { return true }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let format = ComicFormat.sniff(url)
        return format == .rar || format == .pdf
    }

    static func importComic(from source: URL, into library: LibraryStore, filling waiting: Waiting? = nil) async throws -> ImportResult {
        let id = UUID()
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        // A file still in iCloud is fetched before its first bytes are looked at.
        await Task.detached(priority: .userInitiated) {
            var failed: NSError?
            NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &failed) { _ in }
        }.value
        let format = ComicFormat.sniff(source)
        let fileName = "\(id.uuidString).\(format == .pdf ? "pdf" : "cbz")"
        let destination = LibraryStore.booksDirectory.appendingPathComponent(fileName)
        do {
            let document: ComicDocument = try await Task.detached(priority: .userInitiated) {
                switch format {
                case .rar: try ComicRarConverter.convert(rar: source, to: destination)
                case .zip, .pdf: try AudiobookImporter.copy(source, to: destination)
                case nil: throw ComicImportError.unreadable
                }
                return try ComicDocument.open(url: destination)
            }.value

            let info = document.info
            // Without ComicInfo, the file name says it: "Saga 012 (2013) (digital).cbz" → "Saga #12".
            let named = ComicName(parsing: source.lastPathComponent)
            let title = info?.displayTitle ?? named.title
            // The original file's size and page count: the same file imported twice matches,
            // even a CBR (whose converted zip differs each time).
            let sourceSize = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let identifier = "comic:\(sourceSize)-\(document.pageCount)"
            let existing = library.existing(identifier: identifier, title: title, matchTitle: false, besides: waiting?.id)
            let handedOver = waiting == nil && existing?.isAway == true
            if let existing, !handedOver {
                try? FileManager.default.removeItem(at: destination)
                return .alreadyInLibrary(existing)
            }

            let coverImage = await Task.detached(priority: .userInitiated) { document.image(at: 0, maxPixels: 900) }.value
            var coverFileName: String?
            if let coverImage, let data = UIImage(cgImage: coverImage).jpegData(compressionQuality: 0.8) {
                let name = "\(id.uuidString).jpg"
                if (try? data.write(to: LibraryStore.coversDirectory.appendingPathComponent(name))) != nil {
                    coverFileName = name
                }
            }

            var book = LocalBook(
                id: id,
                fileName: fileName,
                title: title,
                authors: info?.writers ?? [],
                identifier: identifier,
                coverFileName: coverFileName,
                addedAt: Date(),
                bookKey: identifier
            )
            book.comic = LocalComic(
                pageCount: document.pageCount,
                rightToLeft: info?.isRightToLeft ?? false,
                format: document.format == .pdf ? "pdf" : "zip",
                series: info?.series ?? named.series,
                number: info?.number ?? named.number,
                volume: info?.volume ?? named.volume,
                year: info?.year ?? named.year
            )
            if handedOver, let existing {
                library.fill(existing.id, with: book, known: true)
                return .alreadyInLibrary(library.book(id: existing.id) ?? existing)
            }
            return finish(book, in: library, filling: waiting)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw PublicationError.from(error)
        }
    }
}

/// Opens comics off the main thread.
@MainActor
enum ComicOpener {
    /// A comic of the library: its file, or a clubmate's on their computer.
    static func open(_ book: LocalBook, in library: LibraryStore) async throws -> ComicDocument {
        do {
            if let source = BookPlaces.shared.lending.remote(book)?.source {
                return try await RemoteFile.waiting { try ComicDocument.open(source: source) }
            }
            let url = library.fileURL(for: book)
            return try await Task.detached(priority: .userInitiated) { try ComicDocument.open(url: url) }.value
        } catch {
            throw PublicationError.from(error)
        }
    }
}

/// Opens EPUBs off the main thread and turns engine errors into reader-facing ones.
@MainActor
enum BookOpener {
    /// An ebook of the library: its file, or a clubmate's on their computer.
    static func open(_ book: LocalBook, in library: LibraryStore) async throws -> EPUBDocument {
        guard let source = BookPlaces.shared.lending.remote(book)?.source else { return try await open(library.fileURL(for: book)) }
        do {
            return try await RemoteFile.waiting { try EPUBDocument.open(source: source) }
        } catch {
            throw PublicationError.from(error)
        }
    }

    static func open(_ url: URL) async throws -> EPUBDocument {
        do {
            return try await Task.detached(priority: .userInitiated) { try EPUBDocument.open(url: url) }.value
        } catch {
            throw PublicationError.from(error)
        }
    }
}

/// Gets a clubmate's book ready to be read from their computer (`OpenCopy`).
@MainActor
enum BorrowedBook {
    /// An ebook up to this size is fetched in one go and kept in memory, so turning a page never
    /// waits. Comics and audiobooks come a stretch at a time.
    private static let most: Int64 = 150 << 20

    static func load(_ id: UUID, from client: ComputerClient, library: LibraryStore?, progress: @escaping @MainActor (Double) -> Void) async throws -> RemoteBook {
        guard let library, let book = library.book(id: id) else { throw CancellationError() }
        let files = try await client.borrowed()
        let told: @Sendable (Double) -> Void = { part in Task { @MainActor in progress(part) } }
        return try await withTaskCancellationHandler {
            do {
                var remote = RemoteBook(client: client, files: files)
                switch book.format {
                case .audiobook:
                    guard files.allSatisfy({ AudioFiles.extensions.contains($0.ext) }) else { throw ComputerProblem.cannotOpen }
                    let names = AudiobookImporter.trackNames(files.map(\.ext))
                    // Read once: it takes a look into every file.
                    if book.audio?.tracks.map(\.fileName) != names {
                        let facts = try await AudiobookImporter.read(files, progress: told)
                        library.update(id) {
                            $0.audio?.tracks = facts.tracks
                            $0.audio?.chapters = facts.chapters
                            if $0.audio?.narrators == nil, !facts.narrators.isEmpty { $0.audio?.narrators = facts.narrators }
                        }
                        if let cover = facts.cover { library.setCover(cover, for: id) }
                    }
                case .ebook:
                    guard let file = files.first, file.ext == "epub" else { throw ComputerProblem.cannotOpen }
                    remote.source = file.size > most ? file : DataSource(try await file.whole(progress: told))
                case .comic:
                    guard let file = files.first, file.ext == "pdf" || file.ext == "cbz" || file.ext == "cbr" else { throw ComputerProblem.cannotOpen }
                    let head = try await RemoteFile.waiting { try file.read(0 ..< min(8, file.size)) }
                    remote.source = ComicFormat.sniff(head) == .rar ? try await unpacked(file, progress: told) : file
                }
                return remote
            } catch {
                files.forEach { $0.close() }
                throw PublicationError.from(error)
            }
        } onCancel: {
            files.forEach { $0.close() }
        }
    }

    /// A RAR can't be read here and there, and is only unpacked from a file. What that takes is
    /// deleted before the first page shows, and the pages stay in memory.
    private static func unpacked(_ file: RemoteFile, progress: @escaping @Sendable (Double) -> Void) async throws -> any ByteSource {
        let data = try await file.whole(progress: progress)
        return try await Task.detached(priority: .userInitiated) {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("borrowed", isDirectory: true)
            // One the app was closed in the middle of.
            try? FileManager.default.removeItem(at: work)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: work) }
            let rar = work.appendingPathComponent("book.cbr"), zip = work.appendingPathComponent("book.cbz")
            try data.write(to: rar)
            try ComicRarConverter.convert(rar: rar, to: zip)
            return DataSource(try Data(contentsOf: zip, options: .alwaysMapped))
        }.value
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
