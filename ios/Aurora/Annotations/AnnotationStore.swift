import CryptoKit
import Foundation
import Observation
import ReaderKit

/// A mark the reader leaves in a book: bookmarks, saved words and highlights; notes come
/// later and share the same file.
struct Annotation: Codable, Identifiable, Hashable {
    enum Kind: String, Codable {
        case bookmark, highlight, note, word
    }

    var id: UUID
    var kind: Kind
    var position: Position
    /// Canonical characters covered (0 for a bookmark).
    var length: Int
    var colour: String?
    /// The first words of the page or the highlighted text.
    var excerpt: String
    var note: String?
    var chapterTitle: String?
    var createdAt: Date
    var updatedAt: Date
    /// For a saved word: the sentence it was in.
    var context: String? = nil
    /// For a saved word: the book it came from, for the list across all books.
    var bookTitle: String? = nil
}

/// One book's annotations, kept on the device in `Annotations/<hash of the book key>.json`
/// under the library folder. The book key is the EPUB's own identifier, so deleting and
/// re-importing the same book finds its bookmarks again. Nothing here leaves the device.
@MainActor
@Observable
final class AnnotationStore {
    let bookKey: String
    private(set) var annotations: [Annotation] = []
    @ObservationIgnored private let fileURL: URL

    static let directory = LibraryStore.rootDirectory.appendingPathComponent("Annotations", isDirectory: true)

    /// `directory` defaults to `AnnotationStore.directory`; tests pass their own.
    init(bookKey: String, directory: URL? = nil) {
        let directory = directory ?? Self.directory
        self.bookKey = bookKey
        let digest = SHA256.hash(data: Data(bookKey.utf8)).map { String(format: "%02x", $0) }.joined()
        fileURL = directory.appendingPathComponent("\(digest).json")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
    }

    /// Bookmarks in reading order.
    var bookmarks: [Annotation] {
        annotations
            .filter { $0.kind == .bookmark }
            .sorted { ($0.position.index, $0.position.offset) < ($1.position.index, $1.position.offset) }
    }

    /// Saved words, newest first.
    var words: [Annotation] {
        annotations.filter { $0.kind == .word }.sorted { $0.createdAt > $1.createdAt }
    }

    /// Highlights in reading order.
    var highlights: [Annotation] {
        annotations
            .filter { $0.kind == .highlight }
            .sorted { ($0.position.index, $0.position.offset) < ($1.position.index, $1.position.offset) }
    }

    /// The highlights in one chapter.
    func highlights(inChapter chapter: Int) -> [Annotation] {
        annotations.filter { $0.kind == .highlight && $0.position.index == chapter }
    }

    /// The saved entry for a word, ignoring case.
    func savedWord(_ word: String) -> Annotation? {
        let key = word.lowercased()
        return annotations.first { $0.kind == .word && $0.excerpt.lowercased() == key }
    }

    /// Saved words from every book on this device, newest first.
    static func allWords(directory: URL? = nil) -> [Annotation] {
        let directory = directory ?? Self.directory
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(File.self, from: Data(contentsOf: $0)) }
            .flatMap { $0.annotations.filter { $0.kind == .word } }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Takes a saved word out of whichever book's file holds it.
    static func removeWord(id: UUID, directory: URL? = nil) {
        let directory = directory ?? Self.directory
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "json" {
            guard var file = try? decoder.decode(File.self, from: Data(contentsOf: url)),
                  file.annotations.contains(where: { $0.id == id }) else { continue }
            file.annotations.removeAll { $0.id == id }
            if let data = try? encoder.encode(file) { try? data.write(to: url, options: .atomic) }
            return
        }
    }

    /// Bookmarks that fall on the text shown (a chapter and a canonical range, end exclusive).
    func bookmarks(inChapter chapter: Int, text: Range<Int>) -> [Annotation] {
        bookmarks.filter { mark in
            guard mark.position.index == chapter else { return false }
            // An empty range is a blank page: nothing can be on it.
            return text.contains(mark.position.offset)
        }
    }

    func add(_ annotation: Annotation) {
        annotations.append(annotation)
        save()
    }

    /// Changes one annotation in place (a highlight's colour or ends).
    func update(id: UUID, _ change: (inout Annotation) -> Void) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        change(&annotations[index])
        annotations[index].updatedAt = Date()
        save()
    }

    /// Takes some annotations out and puts one in, saving once (merging highlights).
    func replace(ids: Set<UUID>, with annotation: Annotation) {
        annotations.removeAll { ids.contains($0.id) }
        annotations.append(annotation)
        save()
    }

    func remove(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        annotations.removeAll { ids.contains($0.id) }
        save()
    }

    // MARK: - File

    private struct File: Codable {
        var version = 1
        var bookKey: String
        var annotations: [Annotation]
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? Self.decoder.decode(File.self, from: data)
        else { return }
        annotations = file.annotations
    }

    private func save() {
        guard let data = try? Self.encoder.encode(File(bookKey: bookKey, annotations: annotations)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
