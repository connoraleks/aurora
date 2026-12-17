import Foundation
import Observation
import UIKit

/// The on-device library: imported EPUB files plus a small JSON index.
/// Files live in Application Support, private to the app.
@MainActor
@Observable
final class LibraryStore {
    private(set) var books: [LocalBook] = []

    nonisolated static let rootDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Library", isDirectory: true)
    }()

    static let booksDirectory = rootDirectory.appendingPathComponent("Books", isDirectory: true)
    static let coversDirectory = rootDirectory.appendingPathComponent("Covers", isDirectory: true)
    private static let indexURL = rootDirectory.appendingPathComponent("library.json")

    init() {
        for dir in [Self.booksDirectory, Self.coversDirectory] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        load()
        // A change still waiting to be written (a page turn) is written before the app can be
        // stopped: leaving the app always passes through the background first.
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.willTerminateNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.flush() }
            }
        }
    }

    var sortedBooks: [LocalBook] {
        books.sorted { ($0.lastOpenedAt ?? $0.addedAt) > ($1.lastOpenedAt ?? $1.addedAt) }
    }

    func book(id: UUID) -> LocalBook? {
        books.first { $0.id == id }
    }

    func fileURL(for book: LocalBook) -> URL {
        Self.booksDirectory.appendingPathComponent(book.fileName)
    }

    /// Covers are read from disk once, then kept: views call this from `body`, which runs
    /// on every redraw (scrolling the shelf used to re-read and re-decode each cover).
    @ObservationIgnored private let coverCache = NSCache<NSString, UIImage>()

    func coverImage(for book: LocalBook) -> UIImage? {
        guard let name = book.coverFileName else { return nil }
        if let hit = coverCache.object(forKey: name as NSString) { return hit }
        // EPUB covers can be several thousand pixels tall; decode at a size a cover is drawn.
        guard let data = try? Data(contentsOf: Self.coversDirectory.appendingPathComponent(name)),
              let image = CoverImages.downsample(data, maxPixels: 900) ?? UIImage(data: data)
        else {
            return nil
        }
        coverCache.setObject(image, forKey: name as NSString)
        return image
    }

    /// The file's own cover at full screen size (the cached one is decoded small, for lists).
    func fullCoverImage(for book: LocalBook, maxPixels: Int = 2400) async -> UIImage? {
        guard let name = book.coverFileName else { return nil }
        let url = Self.coversDirectory.appendingPathComponent(name)
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return CoverImages.downsample(data, maxPixels: maxPixels)
        }.value
    }

    func add(_ book: LocalBook) {
        books.append(book)
        save()
    }

    /// Changes a book. The index file is written a moment later, once for a run of changes:
    /// the reader calls this on every page turn, and writing the whole library each time
    /// (encode + atomic file write, on the main thread) cost a little on every turn.
    func update(_ id: UUID, _ change: (inout LocalBook) -> Void) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        change(&books[index])
        scheduleSave()
    }

    /// Progress logged another way (an audiobook, a paper copy, another phone) that is ahead
    /// of a linked file: the reader opens there next time and offers the way back. Each new
    /// shelf value counts once, so rereading an earlier part doesn't keep jumping forward.
    ///
    /// Progress set back by hand (the shelf is behind what this file last sent) wins too:
    /// the reader opens at the lower place, and syncing starts again from there. Without
    /// this the file's own saved page, and its forward-only sync, put the reader straight
    /// back where they were before they corrected it.
    func noteShelfProgress(_ entries: [ShelfEntry]) {
        for book in books {
            guard let entryId = book.shelfEntryId, let entry = entries.first(where: { $0.id == entryId }) else { continue }
            let shelfPercent = entry.progressPercent
            let shelfUpdatedAt = Timestamp.date(entry.updatedAt)
            if ShelfProgressNote.isSetBack(
                shelfPercent: shelfPercent,
                shelfUpdatedAt: shelfUpdatedAt,
                localPercent: book.percent,
                lastSyncedPercent: book.lastSyncedPercent,
                lastSyncedAt: book.lastSyncedAt
            ) {
                update(book.id) {
                    $0.lastNotedShelfPercent = shelfPercent
                    $0.pendingShelfPercent = shelfPercent
                    $0.lastSyncedPercent = shelfPercent
                    $0.lastSyncedAt = shelfUpdatedAt
                    $0.percent = shelfPercent
                }
                continue
            }
            guard shelfPercent != book.lastNotedShelfPercent else { continue }
            let ahead = shelfPercent > max(book.percent, book.lastSyncedPercent ?? 0) + 1
            update(book.id) {
                $0.lastNotedShelfPercent = shelfPercent
                if ahead { $0.pendingShelfPercent = shelfPercent }
            }
        }
    }

    /// Remembers which series each linked book is in (the reader's own fix, else the
    /// catalog's, else the title), so recaps can look up the earlier books.
    func noteSeries(_ entries: [ShelfEntry]) {
        for book in books where !book.isComic {
            guard let entryId = book.shelfEntryId, let entry = entries.first(where: { $0.id == entryId }) else { continue }
            let series = SeriesShelf.placement(entry.bookcaseSeries).map { LocalSeries(key: $0.key, position: $0.position) }
            if series != book.series { update(book.id) { $0.series = series } }
        }
    }

    /// The books on this phone that come before `book` in its series, first in the series first.
    func earlierInSeries(than book: LocalBook) -> [LocalBook] {
        Self.earlier(in: books, than: book)
    }

    nonisolated static func earlier(in books: [LocalBook], than book: LocalBook) -> [LocalBook] {
        guard let series = seriesPlace(of: book), let position = series.position else { return [] }
        var earlier: [(book: LocalBook, position: Double)] = []
        for other in books where other.id != book.id && !other.isComic && other.bookKey != nil && other.bookKey != book.bookKey {
            guard let theirs = seriesPlace(of: other), theirs.key == series.key,
                  let place = theirs.position, place < position else { continue }
            earlier.append((other, place))
        }
        return earlier.sorted { $0.position < $1.position }.map { $0.book }
    }

    /// From the linked shelf entry; a file that isn't linked goes by its title ("Mistborn #2").
    nonisolated static func seriesPlace(of book: LocalBook) -> LocalSeries? {
        if let series = book.series { return series }
        guard book.shelfEntryId == nil else { return nil }
        return SeriesShelf.placement(SeriesSource(title: book.title)).map { LocalSeries(key: $0.key, position: $0.position) }
    }

    func remove(_ book: LocalBook) {
        try? FileManager.default.removeItem(at: fileURL(for: book))
        if let cover = book.coverFileName {
            try? FileManager.default.removeItem(at: Self.coversDirectory.appendingPathComponent(cover))
        }
        books.removeAll { $0.id == book.id }
        save()
    }

    /// An already-imported copy of the same book, so re-importing doesn't duplicate it.
    /// Comics match by file only: "Saga #12" and "Saga #13" look alike by title.
    func existing(identifier: String?, title: String, matchTitle: Bool = true) -> LocalBook? {
        if let identifier, !identifier.isEmpty, let match = books.first(where: { $0.identifier == identifier }) {
            return match
        }
        guard matchTitle else { return nil }
        return books.first { !$0.isComic && TitleMatch.matches($0.title, title) }
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        books = (try? decoder.decode([LocalBook].self, from: data)) ?? []
        tidyComicTitles()
    }

    /// Comics imported before titles were read from file names kept the raw name
    /// ("… v02 - The Agency (2026) (digital) (Son of Ultron-Empire)"). Tidies them once.
    private func tidyComicTitles() {
        var changed = false
        for index in books.indices where books[index].isComic && ComicName.looksRaw(books[index].title) {
            let name = ComicName(parsing: books[index].title)
            books[index].title = name.title
            if books[index].comic?.series == nil {
                books[index].comic?.series = name.series
                books[index].comic?.number = name.number
                books[index].comic?.volume = name.volume
                books[index].comic?.year = name.year
            }
            changed = true
        }
        if changed { save() }
    }

    // MARK: - Writing the index

    /// Writes happen here, one at a time and in order, off the main thread.
    private static let writer = DispatchQueue(label: "aurora.library.index", qos: .utility)
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    /// Writes soon, once for a run of changes (page turns).
    private func scheduleSave() {
        guard pendingSave == nil else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    /// Writes any waiting change now and waits for it (the app is going to the background).
    func flush() {
        guard pendingSave != nil else { return }
        save()
        Self.writer.sync {}
    }

    /// Writes the index now (adding, removing and tidying books, which are rare).
    private func save() {
        pendingSave?.cancel()
        pendingSave = nil
        let books = books
        let url = Self.indexURL
        Self.writer.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(books) else { return }
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
