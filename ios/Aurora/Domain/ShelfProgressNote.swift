import Foundation

/// Compares a linked file with its shelf entry, to tell a place set back by hand from
/// the file's own (forward-only) syncs.
enum ShelfProgressNote {
    /// The shelf is more than a point behind both this file and what it last sent, and it
    /// changed after that send, so someone set the place back (the log sheet, the website,
    /// another phone). A shelf fetched before the file's last send landed is older than the
    /// send, so it doesn't count. A file that has never synced is left alone: its first
    /// sync hasn't caught the shelf up yet.
    static func isSetBack(
        shelfPercent: Double,
        shelfUpdatedAt: Date?,
        localPercent: Double,
        lastSyncedPercent: Double?,
        lastSyncedAt: Date?
    ) -> Bool {
        guard let synced = lastSyncedPercent, let shelfUpdatedAt else { return false }
        if let lastSyncedAt, shelfUpdatedAt <= lastSyncedAt { return false }
        return shelfPercent < synced - 1 && shelfPercent < localPercent - 1
    }
}
