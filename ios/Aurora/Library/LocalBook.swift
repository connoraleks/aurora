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

    /// Readium `Locator` JSON for resuming exactly where the reader left off.
    var lastLocatorJSON: String?
    /// 0–100, from the locator's total progression.
    var percent: Double = 0
    var chapter: String?

    /// The Aurora shelf entry this file reads for. Nil until linked.
    var shelfEntryId: UUID?
    var auroraBookId: UUID?
    var lastSyncedPercent: Double?
    var lastSyncedAt: Date?

    var authorLine: String {
        authors.isEmpty ? "Unknown author" : authors.joined(separator: ", ")
    }

    var isLinked: Bool { shelfEntryId != nil }
}
