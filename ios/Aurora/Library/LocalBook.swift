import Foundation

/// A book, comic or audiobook file the reader imported onto this device. The file never leaves the device;
/// only the link to an Aurora shelf entry and reading positions are synced.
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
    var chapter: String?

    /// The Aurora shelf entry this file reads for. Nil until linked.
    var shelfEntryId: UUID?
    var auroraBookId: UUID?
    var lastSyncedPercent: Double?
    var lastSyncedAt: Date?
    /// Aurora progress logged another way that this file should open at: ahead of it (an
    /// audiobook, say) or behind it (the reader set their place back by hand). The reader
    /// jumps there once on the next open, offers the way back, then clears it.
    var pendingShelfPercent: Double?
    /// The shelf percent last compared with this file, so each new value counts once.
    var lastNotedShelfPercent: Double?

    /// The furthest place the shelf is known to have: this file's last send, or progress
    /// logged another way since. Automatic saves only go past it; by the last send alone, a
    /// file at 10% whose book was logged at 40% elsewhere pulled the shelf back to 11%.
    var furthestKnownPercent: Double? {
        [lastSyncedPercent, lastNotedShelfPercent].compactMap { $0 }.max()
    }

    /// The series this book is in and its number, from the linked shelf entry. Lets recaps
    /// of a later book know the people from the earlier ones (`SeriesMemory`).
    var series: LocalSeries?

    /// The file in a linked folder this was copied from ("<folder id>/<path in folder>"),
    /// so the folder's list knows it's already on the phone.
    var sourceKey: String?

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
