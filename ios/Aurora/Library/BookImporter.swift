import Foundation
import ReadiumShared
import UIKit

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
            let publication = try await PublicationService.shared.open(fileAt: destination)
            let metadata = publication.metadata
            let title = metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
                ?? source.deletingPathExtension().lastPathComponent
            let identifier = metadata.identifier

            if let existing = library.existing(identifier: identifier, title: title) {
                try? FileManager.default.removeItem(at: destination)
                return .alreadyInLibrary(existing)
            }

            var coverFileName: String?
            if case .success(let image?) = await publication.cover(),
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
                authors: metadata.authors.map(\.name).filter { !$0.isEmpty },
                identifier: identifier,
                isbn13: ISBN.isbn13(from: identifier),
                coverFileName: coverFileName,
                addedAt: Date()
            )
            library.add(book)
            return .added(book)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
