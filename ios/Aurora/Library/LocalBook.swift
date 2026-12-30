import Foundation

/// A book, comic or audiobook file the reader imported onto this device. We never get the file:
/// it stays on the device and, when the reader wants that, in their own iCloud (`CloudLibrary`).
/// Only the link to an Aurora shelf entry and reading positions are synced with their account.
struct LocalBook: Codable, Identifiable, Hashable {
    let id: UUID
    /// File name inside `LibraryStore.booksDirectory`.
    var fileName: String
    var title: String
    var authors: [String]
    var identifier: String?
    var isbn13: String?
    var coverFileName: String?
    var addedAt: Date
    var lastOpenedAt: Date?
    /// ReaderKit's stable key for the book (its unique identifier, or a hash of the file).
    /// Highlights and bookmarks will be stored under it. Nil for books imported before ReaderKit.
    var bookKey: String?

    /// Where the reader left off: ReaderKit `PositionCodec` JSON (books opened before
    /// ReaderKit hold a Readium `Locator`, migrated on first open).
    var lastLocatorJSON: String?
    /// 0–100, by characters read.
    var percent: Double = 0
    /// Setting it, even to the same chapter, forgets what was left of it: whoever moves the place
    /// says again how much is left, or nothing does.
    var chapter: String? {
        didSet { (chapterPagesLeft, chapterSecondsLeft) = (nil, nil) }
    }
    /// What was left of the chapter when the place was saved, for Home: pages in the book reader
    /// (at the text size it was read in), listening time at your speed in the audiobook player.
    var chapterPagesLeft: Int?
    var chapterSecondsLeft: TimeInterval?

    /// The Aurora shelf entry this file reads for. Nil until linked.
    var shelfEntryId: UUID?
    var auroraBookId: UUID?
    /// The book was in the library with a cover of its own before this file joined it, so that
    /// cover stays: adding a file never changes what a book looks like. Nil when the book was
    /// added from the file, or the reader chose the file's cover; then the file's shows.
    var keepsShelfCover: Bool?
    var lastSyncedPercent: Double?
    var lastSyncedAt: Date?
    /// Aurora progress logged another way that this file should open at: ahead of it (an
    /// audiobook, say) or behind it (the reader set their place back by hand). The reader
    /// jumps there once on the next open, offers the way back, then clears it.
    var pendingShelfPercent: Double?
    /// When that progress was logged, to tell which is newer: it, or the page read on another device.
    var pendingShelfAt: Date?
    /// The shelf percent last compared with this file, so each new value counts once.
    var lastNotedShelfPercent: Double?

    // Your exact place on every device (`PlaceSync`, `PlaceRules`).

    /// When the reader last turned a page here, or on the device this place came from.
    var placeChangedAt: Date?
    /// The `placeChangedAt` the account was last sent. Older than that one: still to send.
    var placeSentAt: Date?
    /// A page read later on another device. The book opens there next time.
    var otherPlace: ReadingPlace?

    /// The furthest place the shelf is known to have: this file's last send, or progress
    /// logged another way since. Automatic saves only go past it; by the last send alone, a
    /// file at 10% whose book was logged at 40% elsewhere pulled the shelf back to 11%.
    var furthestKnownPercent: Double? {
        [lastSyncedPercent, lastNotedShelfPercent].compactMap { $0 }.max()
    }

    /// The series this book is in and its number, from the linked shelf entry. Lets recaps
    /// of a later book know the people from the earlier ones (`SeriesMemory`).
    var series: LocalSeries?

    /// The book in one of the reader's places this came from (`PlaceKey.ref`), so the place's list
    /// knows it's already on the phone. For a home server it is also where to fetch it again.
    var sourceKey: String?

    /// Whose it is, for a clubmate's book (`borrowedFile`). It has no file here unless it was taken
    /// offline: it opens from their iCloud, and this keeps the reader's place in it.
    var lentBy: String?

    // The file in the reader's iCloud (`CloudLibrary`, `CloudShelf`). Never set for audiobooks,
    // but for `awaitsDownload`, which every place uses.

    /// Its path in the app's iCloud folder. Nil while it isn't kept there.
    var cloudPath: String?
    /// True until its file has been downloaded to this device; `fileName` is empty then.
    var awaitsDownload: Bool?
    /// The link iCloud's record had when the two last agreed, to tell which side changed since.
    var cloudEntryId: UUID?
    /// The copy here is left out of the device's backup, because iCloud has it.
    var skipsBackup: Bool?

    /// Set for comics (CBZ, CBR converted at import, or PDF), read as page images by the
    /// comic reader. Nil for EPUBs.
    var comic: LocalComic?

    var isComic: Bool { comic != nil }

    /// Set for audiobooks (M4B, M4A or MP3 files kept in their own folder, named by
    /// `fileName`), played by the audiobook player. Nil for EPUBs and comics.
    var audio: LocalAudio?

    var isAudio: Bool { audio != nil }

    var authorLine: String {
        authors.isEmpty ? "Unknown author" : authors.joined(separator: ", ")
    }

    var isLinked: Bool { shelfEntryId != nil }

    /// Whether the cover inside this file is what its shelf entry shows. The reader's own pick
    /// of cover art always comes first.
    func showsItsCover(for entry: ShelfEntry) -> Bool {
        entry.ownCoverUrl == nil && isDefaultCover(for: entry)
    }

    /// Whether the cover inside this file is what shows when the reader has picked none.
    func isDefaultCover(for entry: ShelfEntry) -> Bool {
        keepsShelfCover != true || entry.book.coverUrl == nil
    }
}

/// Where a book sits in a series: `SeriesShelf.key` of the series name, and its number.
struct LocalSeries: Codable, Hashable {
    var key: String
    var position: Double?
}

/// A comic file's own facts and where the reader is in it.
struct LocalComic: Codable, Hashable {
    var pageCount: Int
    /// The page showing (0-based); with two pages side by side, the later one.
    var page: Int = 0
    /// Read right to left (manga). From the file's ComicInfo, or the reader's choice.
    var rightToLeft = false
    /// Read by scrolling down one long strip (webtoons). Nil until the reader chooses:
    /// then it's on for files whose pages are long strips, off for the rest.
    var vertical: Bool?
    /// "pdf" or "zip".
    var format: String
    var series: String?
    var number: String?
    var volume: Int?
    var year: Int?
    /// Bookmarked pages (0-based), in order. Nil until the first bookmark.
    var bookmarks: [Int]?

    /// The name to look it up by in the comic database.
    func name(fallbackTitle: String) -> ComicName {
        guard let series, !series.isEmpty else { return ComicName(parsing: fallbackTitle) }
        return ComicName(series: series, number: number, volume: volume, year: year)
    }

    /// A PDF can be anything; a comic archive is a comic.
    var isComicArchive: Bool { format != "pdf" }

    /// The Book Worms kind to give it when it's added from the file.
    var suggestedKind: ComicKind? {
        guard isComicArchive else { return nil }
        if rightToLeft { return .manga }
        return number == nil || volume != nil ? .collected : .issue
    }
}
