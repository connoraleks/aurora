import CryptoKit
import Foundation
import Observation
import ReaderKit

/// A mark the reader leaves in a book: a bookmark, a saved word, or a highlight with an
/// optional note.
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
/// re-importing the same book finds its bookmarks again.
///
/// The file is also what is kept in step with the reader's account (`AnnotationSync`): it
/// remembers which marks changed here and which were removed until they have been sent, and
/// takes in what other devices changed. Screens use `open(bookKey:)`, so the reader and the
/// sync share one copy of a book's marks.
@MainActor
@Observable
final class AnnotationStore {
    let bookKey: String
    private(set) var annotations: [Annotation] = []
    /// What still has to be sent, and who these marks are kept with (see `AnnotationFile`).
    @ObservationIgnored private var unsynced: Set<UUID> = []
    @ObservationIgnored private var removed: [AnnotationFile.Removal] = []
    @ObservationIgnored private(set) var owner: UUID?
    @ObservationIgnored private var book: UUID?
    @ObservationIgnored private var sentBook: UUID?
    @ObservationIgnored private let fileURL: URL
    /// True for the stores the app's screens share: their changes are sent to the account.
    @ObservationIgnored private var isShared = false
    /// The marks changed because another device changed them: a page showing them draws again.
    @ObservationIgnored var onRemoteChange: (() -> Void)?

    static let directory = LibraryStore.rootDirectory.appendingPathComponent("Annotations", isDirectory: true)

    /// Called when a mark is added, changed or removed here (`AnnotationSync` sends it).
    static var onLocalChange: (() -> Void)?

    private final class Weak {
        weak var store: AnnotationStore?
        init(_ store: AnnotationStore) { self.store = store }
    }

    private static var live: [String: Weak] = [:]

    /// The one store for a book's marks while anything is using it: the open reader and the
    /// sync change the same copy, so neither writes over the other.
    static func open(bookKey: String) -> AnnotationStore {
        if let store = live[bookKey]?.store { return store }
        live = live.filter { $0.value.store != nil }
        let store = AnnotationStore(bookKey: bookKey)
        store.isShared = true
        live[bookKey] = Weak(store)
        return store
    }

    /// A store of its own for `directory` (tests pass theirs). The app's screens use `open(bookKey:)`.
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

    /// Every book's file in `directory`, as saved.
    static func files(directory: URL? = nil) -> [AnnotationFile] {
        let directory = directory ?? Self.directory
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(AnnotationFile.self, from: Data(contentsOf: $0)) }
    }

    /// Saved words from every book, newest first: the ones saved on this device and, with
    /// sync on, the ones saved on the reader's other devices.
    static func allWords(directory: URL? = nil) -> [Annotation] {
        files(directory: directory)
            .flatMap { $0.annotations.filter { $0.kind == .word } }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Takes a saved word out of whichever book's file holds it.
    static func removeWord(id: UUID, directory: URL? = nil) {
        guard let file = files(directory: directory).first(where: { $0.annotations.contains { $0.id == id } }) else { return }
        let store = directory == nil ? open(bookKey: file.bookKey) : AnnotationStore(bookKey: file.bookKey, directory: directory)
        store.remove(ids: [id])
    }

    /// Bookmarks that fall on the text shown (a chapter and a canonical range, end exclusive).
    func bookmarks(inChapter chapter: Int, text: Range<Int>) -> [Annotation] {
        bookmarks.filter { mark in
            guard mark.position.index == chapter else { return false }
            // An empty range is a blank page: nothing can be on it.
            return text.contains(mark.position.offset)
        }
    }

    // MARK: - Changes made here

    func add(_ annotation: Annotation) {
        insert(annotation)
        save(changedHere: true)
    }

    /// Changes one annotation in place (a highlight's colour, ends or note).
    func update(id: UUID, _ change: (inout Annotation) -> Void) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        let before = annotations[index]
        change(&annotations[index])
        // Stamped after the change it replaces, so it wins over what any device had.
        annotations[index].updatedAt = AnnotationTime.stamp(after: before.updatedAt)
        unsynced.insert(id)
        save(changedHere: true)
    }

    /// Takes some annotations out and puts one in, saving once (merging highlights).
    func replace(ids: Set<UUID>, with annotation: Annotation) {
        drop(ids)
        insert(annotation)
        save(changedHere: true)
    }

    /// Shortens, takes out and puts in highlights, saving once (taking a highlight off some words).
    func apply(_ change: HighlightEdit.Change) {
        for mark in change.changed {
            guard let index = annotations.firstIndex(where: { $0.id == mark.id }) else { continue }
            let before = annotations[index].updatedAt
            annotations[index] = mark
            annotations[index].updatedAt = AnnotationTime.stamp(after: before)
            unsynced.insert(mark.id)
        }
        drop(Set(change.removed.map(\.id)))
        change.added.forEach(insert)
        save(changedHere: true)
    }

    func remove(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        drop(ids)
        save(changedHere: true)
    }

    private func insert(_ annotation: Annotation) {
        var mark = annotation
        // Whole seconds, which is what the file keeps: the time sent is the time kept.
        mark.createdAt = Date(timeIntervalSince1970: mark.createdAt.timeIntervalSince1970.rounded(.down))
        mark.updatedAt = AnnotationTime.stamp()
        annotations.append(mark)
        unsynced.insert(mark.id)
    }

    private func drop(_ ids: Set<UUID>) {
        let gone = annotations.filter { ids.contains($0.id) }
        guard !gone.isEmpty else { return }
        annotations.removeAll { ids.contains($0.id) }
        unsynced.subtract(ids)
        // Nothing from a file that was never synced is on the account, so there is nobody to tell.
        guard owner != nil else { return }
        let at = AnnotationTime.stamp(after: gone.map(\.updatedAt).max())
        removed.append(contentsOf: gone.map { AnnotationFile.Removal(id: $0.id, at: at) })
    }

    // MARK: - Keeping in step with the account

    /// Whether anything here still has to be sent.
    var hasUnsent: Bool { snapshot.hasUnsent }

    /// Keeps this file with `user`'s account. False when it is kept with someone else's (two
    /// people share this device): then it is left alone.
    @discardableResult
    func claim(for user: UUID) -> Bool {
        if owner == nil {
            owner = user
            save()
        }
        return owner == user
    }

    /// The catalog book this file is linked to in the library on this device.
    func noteBook(_ linked: UUID?) {
        guard let linked, linked != book else { return }
        book = linked
        save()
    }

    /// Takes in what the account has for this book (changes from the reader's other devices).
    func merge(_ rows: [RemoteAnnotation]) {
        var file = snapshot
        let before = file
        let marksChanged = AnnotationMerge.apply(rows, to: &file)
        guard file != before else { return }
        adopt(file)
        save()
        if marksChanged { onRemoteChange?() }
    }

    func pendingRows() -> [AnnotationRow] { AnnotationMerge.rows(for: snapshot) }

    func markSent(_ rows: [AnnotationRow]) {
        var file = snapshot
        AnnotationMerge.markSent(rows, in: &file)
        unsynced = file.unsynced
        save()
    }

    func pendingRemovals() -> [(at: Date, ids: [UUID])] { AnnotationMerge.removals(for: snapshot) }

    func markRemovalsSent(_ ids: [UUID]) {
        removed.removeAll { ids.contains($0.id) }
        save()
    }

    /// The catalog book the account's rows for this file should carry, when they don't yet.
    var bookToLink: UUID? { book != sentBook ? book : nil }

    func markLinked(_ linked: UUID) {
        sentBook = linked
        save()
    }

    // MARK: - File

    private var snapshot: AnnotationFile {
        var file = AnnotationFile(bookKey: bookKey, annotations: annotations)
        file.unsynced = unsynced
        file.removed = removed
        file.owner = owner
        file.book = book
        file.sentBook = sentBook
        return file
    }

    private func adopt(_ file: AnnotationFile) {
        if annotations != file.annotations { annotations = file.annotations }
        unsynced = file.unsynced
        removed = file.removed
        owner = file.owner
        book = file.book
        sentBook = file.sentBook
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
              let file = try? Self.decoder.decode(AnnotationFile.self, from: data)
        else { return }
        adopt(file)
    }

    private func save(changedHere: Bool = false) {
        guard let data = try? Self.encoder.encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
        if changedHere, isShared { Self.onLocalChange?() }
    }
}
