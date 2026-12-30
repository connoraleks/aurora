import Foundation
import Observation
import UIKit

/// The on-device library: imported EPUB, comic and audiobook files plus a small JSON index.
/// Files live in Application Support, private to the app.
@MainActor
@Observable
final class LibraryStore {
    private(set) var books: [LocalBook] = []
    /// A file was added or removed, or its link to a book changed (`CloudLibrary` listens).
    @ObservationIgnored var filesChanged: (() -> Void)?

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

    /// The book's file; for an audiobook, the folder that holds its audio files.
    func fileURL(for book: LocalBook) -> URL {
        Self.booksDirectory.appendingPathComponent(book.fileName)
    }

    /// One audio file of an audiobook.
    func trackURL(for book: LocalBook, track: Int) -> URL? {
        guard let audio = book.audio, audio.tracks.indices.contains(track) else { return nil }
        return fileURL(for: book).appendingPathComponent(audio.tracks[track].fileName)
    }

    /// The file a book is made of, or an audiobook's in playing order.
    func files(of book: LocalBook) -> [URL] {
        book.audio.map { audio in audio.tracks.indices.compactMap { trackURL(for: book, track: $0) } } ?? [fileURL(for: book)]
    }

    /// The EPUB or comic on this phone for a shelf entry (a book can also have an audiobook).
    func readable(for entryId: UUID) -> LocalBook? {
        file(for: entryId) { !$0.isAudio }
    }

    /// The audiobook on this phone for a shelf entry.
    func audiobook(for entryId: UUID) -> LocalBook? {
        file(for: entryId) { $0.isAudio }
    }

    /// Your own before a borrowed one, which goes back.
    private func file(for entryId: UUID, _ isKind: (LocalBook) -> Bool) -> LocalBook? {
        let files = books.filter { $0.shelfEntryId == entryId && isKind($0) }
        return files.first { !$0.isBorrowed } ?? files.first
    }

    /// Every file on this phone for a shelf entry: the one to read first, then the audiobook.
    func files(for entryId: UUID) -> [LocalBook] {
        [readable(for: entryId), audiobook(for: entryId)].compactMap { $0 }
    }

    /// The file "Continue" opens for a shelf entry: the format used last, when the book is
    /// on this phone both ways.
    func lastUsed(for entryId: UUID) -> LocalBook? {
        files(for: entryId).max { ($0.lastOpenedAt ?? $0.addedAt) < ($1.lastOpenedAt ?? $1.addedAt) }
    }

    /// A linked file's own cover, shown for its shelf entry in place of the catalog's art when
    /// the book came from the file (`LocalBook.showsItsCover`). The EPUB's or comic's; an
    /// audiobook's square art is cut down to a book's shape, so it stands in only when the book
    /// has no cover.
    func entryCover(for entry: ShelfEntry) -> UIImage? {
        guard entry.ownCoverUrl == nil else { return nil }
        if let file = readable(for: entry.id) { return file.showsItsCover(for: entry) ? coverImage(for: file) : nil }
        if entry.coverUrl == nil, let audio = audiobook(for: entry.id) { return coverImage(for: audio) }
        return nil
    }

    /// The file name of the cover `entryCover` takes from an EPUB or comic, for the widgets.
    func entryCoverFile(for entry: ShelfEntry) -> String? {
        readable(for: entry.id).flatMap { $0.showsItsCover(for: entry) ? $0.coverFileName : nil }
    }

    /// How far ahead one format must be before the other follows. A quarter of a point is
    /// about a page of a novel, or a minute or two of its audiobook: closer than that and
    /// the two are already in the same place.
    nonisolated static let handOverStep = 0.25

    /// The book's other format on this phone moved ahead: `id` (the EPUB, say) reached
    /// `percent`, so the audiobook of the same shelf entry opens there next time, and the
    /// other way round. The same hand-over `noteShelfProgress` does once the shelf reloads,
    /// without waiting for it (or for a connection).
    func handOver(from id: UUID) {
        guard let source = book(id: id) else { return }
        let percent = source.percent
        for other in Self.followers(of: source, in: books) {
            update(other) {
                $0.pendingShelfPercent = percent
                $0.pendingShelfAt = Date()
                $0.lastNotedShelfPercent = percent
            }
        }
    }

    /// The files that should follow `source`: the same shelf entry's other format, when it is behind.
    nonisolated static func followers(of source: LocalBook, in books: [LocalBook]) -> [UUID] {
        guard let entryId = source.shelfEntryId else { return [] }
        return books
            .filter { $0.id != source.id && $0.shelfEntryId == entryId && $0.isAudio != source.isAudio }
            .filter { source.percent > $0.percent + handOverStep }
            .map(\.id)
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

    /// A cover from the book's place, for a file that has none of its own.
    func setCover(_ data: Data, for id: UUID) {
        guard book(id: id)?.coverFileName == nil, let image = UIImage(data: data)?.jpegData(compressionQuality: 0.8) else { return }
        let name = "\(id.uuidString).jpg"
        guard (try? image.write(to: Self.coversDirectory.appendingPathComponent(name))) != nil else { return }
        update(id) { $0.coverFileName = name }
    }

    func add(_ book: LocalBook) {
        books.append(book)
        save()
        filesChanged?()
    }

    /// The file of a book that was only in iCloud, or another place, is here now (`LocalBook.arrived`).
    func fill(_ id: UUID, with file: LocalBook, known: Bool) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        books[index].arrived(as: file, known: known)
        // It had a cover already: the one just read isn't needed.
        if let extra = file.coverFileName, extra != books[index].coverFileName {
            try? FileManager.default.removeItem(at: Self.coversDirectory.appendingPathComponent(extra))
        }
        save()
        filesChanged?()
    }

    /// Takes a book's file off this device and keeps everything else: it is in iCloud still, or on
    /// a home server, and comes back down when it is opened.
    func letGoOfFile(_ id: UUID) {
        guard let index = books.firstIndex(where: { $0.id == id }), !books[index].isAway,
              books[index].home != nil || (books[index].cloudPath != nil && !books[index].isAudio) else { return }
        if books[index].isAudio { AudiobookPlayer.shared.bookRemoved(id) }
        if !books[index].fileName.isEmpty { try? FileManager.default.removeItem(at: fileURL(for: books[index])) }
        books[index].fileName = ""
        books[index].awaitsDownload = true
        books[index].skipsBackup = nil
        save()
    }

    /// Changes a book. The index file is written a moment later, once for a run of changes:
    /// the reader calls this on every page turn, and writing the whole library each time
    /// (encode + atomic file write, on the main thread) cost a little on every turn.
    func update(_ id: UUID, _ change: (inout LocalBook) -> Void) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        let link = books[index].shelfEntryId
        change(&books[index])
        scheduleSave()
        if books[index].shelfEntryId != link { filesChanged?() }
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
                    $0.pendingShelfAt = shelfUpdatedAt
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
                if ahead {
                    $0.pendingShelfPercent = shelfPercent
                    $0.pendingShelfAt = shelfUpdatedAt
                }
            }
        }
    }

    /// Remembers which series each linked book is in (the reader's own fix, else the
    /// catalog's, else the title), so recaps can look up the earlier books.
    func noteSeries(_ entries: [ShelfEntry]) {
        for book in books where !book.isComic && !book.isAudio {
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
        for other in books where other.id != book.id && !other.isComic && !other.isAudio && other.bookKey != nil && other.bookKey != book.bookKey {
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
        // An audiobook that's playing stops first.
        if book.isAudio { AudiobookPlayer.shared.bookRemoved(book.id) }
        // Without a name this would be the folder of every book.
        if !book.fileName.isEmpty { try? FileManager.default.removeItem(at: fileURL(for: book)) }
        if let cover = book.coverFileName {
            try? FileManager.default.removeItem(at: Self.coversDirectory.appendingPathComponent(cover))
        }
        books.removeAll { $0.id == book.id }
        save()
        filesChanged?()
    }

    /// An already-imported copy of the same book, so re-importing doesn't duplicate it.
    /// Comics match by file only: "Saga #12" and "Saga #13" look alike by title.
    /// - Parameter waiting: the book whose file this is, when it was awaited from its place.
    func existing(identifier: String?, title: String, matchTitle: Bool = true, besides waiting: UUID? = nil) -> LocalBook? {
        // A borrowed copy is no reason to turn the reader's own away.
        let books = books.filter { $0.id != waiting && !$0.isBorrowed }
        if let identifier, !identifier.isEmpty, let match = books.first(where: { $0.identifier == identifier }) {
            return match
        }
        guard matchTitle else { return nil }
        // The whole title: by the part before the colon alone, "Mistborn: The Well of Ascension"
        // was taken for "Mistborn: The Final Empire" and never added.
        return books.first { !$0.isComic && !$0.isAudio && FileMatch.sameTitle($0.title, title) }
    }

    // MARK: - Tying a file to a book

    /// Ties a file to a book in the library, so reading or listening here moves its progress.
    /// - Parameter isNew: the book was only just added to the library, from this file.
    func link(_ id: UUID, to entry: ShelfEntry, isNew: Bool = false, api: AuroraAPI? = nil) {
        update(id) { Self.tie(&$0, to: entry, isNew: isNew) }
        guard let file = book(id: id) else { return }
        // What a place offered for this book makes way for the file itself.
        for offer in PlaceShelf.replaced(by: file, in: books) {
            if let book = book(id: offer) { remove(book) }
        }
        guard file.isAudio else { return }
        noteLength(of: id, for: entry, api: api)
        AudiobookPlayer.shared.linkChanged()
    }

    /// The copy's length, so "3h 12m of 11h" shows on the book and listening time counts. Only once
    /// it is here: a server's audiobook may be offered for a book that is read on paper.
    func noteLength(of id: UUID, for entry: ShelfEntry, api: AuroraAPI?) {
        guard let api, entry.totalSeconds == nil, let file = book(id: id), !file.isAway, let audio = file.audio else { return }
        let seconds = Int(audio.totalSeconds.rounded())
        Task { try? await api.setListeningLength(entryId: entry.id, seconds: seconds) }
    }

    nonisolated static func tie(_ file: inout LocalBook, to entry: ShelfEntry, isNew: Bool = false) {
        file.shelfEntryId = entry.id
        file.auroraBookId = entry.bookId
        file.keepsShelfCover = !isNew && entry.coverUrl != nil ? true : nil
        // Start from the server's position so the first sync isn't a step backwards by accident.
        file.lastSyncedPercent = entry.progressPercent
        file.lastSyncedAt = Date()
        file.lastNotedShelfPercent = entry.progressPercent
        // Already some way into it (a paper copy, another phone): the file opens there.
        let underway = entry.status == "reading" || entry.status == "want_to_read"
        file.pendingShelfPercent = underway && entry.progressPercent > file.percent + 1 ? entry.progressPercent : nil
        file.pendingShelfAt = Timestamp.date(entry.updatedAt)
    }

    /// Entries that already have a file like this one: the EPUB (or comic), or the audiobook. One
    /// a place only offers doesn't count, and makes way (`link`); nor does one that is borrowed.
    func taken(like file: LocalBook) -> Set<UUID> {
        Set(books.filter { $0.id != file.id && $0.isAudio == file.isAudio && !$0.isOffer && !$0.isBorrowed }.compactMap(\.shelfEntryId))
    }

    private func load() {
        // What another store saved a moment ago may still be waiting to be written. The app opens
        // its library once, at launch, with nothing waiting; the tests open one after another.
        Self.writer.sync {}
        guard let data = try? Data(contentsOf: Self.indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        books = (try? decoder.decode([LocalBook].self, from: data)) ?? []
        tidyComicTitles()
        nameBareChapters()
    }

    /// Up to 1.4 a place was saved with the chapter's name as the file has it, so Home said only
    /// "I" under a book's title. The reader saves "Chapter I" now; this names the ones saved
    /// before, once. Not at every launch: a bare number the reader still saves is a section of a
    /// chapter, or a part (`Chapters.names`), and stays one.
    private func nameBareChapters() {
        let done = "library.bareChaptersNamed"
        guard !UserDefaults.standard.bool(forKey: done) else { return }
        UserDefaults.standard.set(true, forKey: done)
        var changed = false
        for index in books.indices {
            guard let chapter = books[index].chapter, Chapters.name(chapter) != chapter else { continue }
            books[index].chapter = Chapters.name(chapter)
            changed = true
        }
        if changed { save() }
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
