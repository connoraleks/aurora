import Foundation
import ReaderKit
import UIKit

enum PublicationError: LocalizedError {
    case cannotOpen(String)
    case protected
    case unsupported

    var errorDescription: String? {
        switch self {
        case .cannotOpen(let detail):
            return "This book couldn't be opened. \(detail)"
        case .protected:
            return "This book is DRM-protected (for example from Kindle or Apple Books), so it can't be opened here. You can still log your progress on the Book Worms website."
        case .unsupported:
            return "Book Worms reads EPUB books for now."
        }
    }

    /// Maps the engine's errors onto the wording readers see.
    static func from(_ error: Error) -> Error {
        guard let epub = error as? EPUBError else { return error }
        switch epub {
        case .protected: return PublicationError.protected
        case .notAZip, .missingContainer, .missingPackage: return PublicationError.unsupported
        case .malformedChapter: return PublicationError.cannotOpen(epub.localizedDescription)
        }
    }
}

/// Copies a picked EPUB into the app's private library and reads its metadata.
@MainActor
enum BookImporter {
    enum ImportResult {
        case added(LocalBook)
        case alreadyInLibrary(LocalBook)
    }

    static func importBook(from source: URL, into library: LibraryStore) async throws -> ImportResult {
        let id = UUID()
        let fileName = "\(id.uuidString).epub"
        let destination = LibraryStore.booksDirectory.appendingPathComponent(fileName)

        // Files from the document picker or "Open in" are security-scoped.
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        try FileManager.default.copyItem(at: source, to: destination)

        do {
            let document = try await BookOpener.open(destination)
            let metadata = document.metadata
            let title = metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
                ?? source.deletingPathExtension().lastPathComponent
            let identifier = metadata.identifier

            if let existing = library.existing(identifier: identifier, title: title) {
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
            library.add(book)
            return .added(book)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }
}

/// Opens EPUBs off the main thread and turns engine errors into reader-facing ones.
enum BookOpener {
    static func open(_ url: URL) async throws -> EPUBDocument {
        do {
            return try await Task.detached(priority: .userInitiated) { try EPUBDocument.open(url: url) }.value
        } catch {
            throw PublicationError.from(error)
        }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
