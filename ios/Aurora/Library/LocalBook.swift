import Foundation

/// A book file the reader imported onto this device. The file never leaves the device;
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

    var authorLine: String {
        authors.isEmpty ? "Unknown author" : authors.joined(separator: ", ")
    }

    var isLinked: Bool { shelfEntryId != nil }
}
