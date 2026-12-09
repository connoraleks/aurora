import Foundation

/// Decides when a reading position is worth sending to Aurora.
///
/// Every sync is a row in `progress_events` and moves the reader's spoiler gate, so we
/// send on meaningful movement rather than every page turn: at least one percentage
/// point, finishing the book, or any change once a couple of minutes have passed.
/// Closing the book or leaving the app forces a sync of whatever changed.
///
/// Only forward moves sync. Browsing back (the contents, a link, the start of the book)
/// must never pull the reader's spoiler gate or the club's race line backwards.
struct ProgressPolicy {
    var minimumStep: Double = 1.0
    var minimumInterval: TimeInterval = 120

    /// Percent of the whole book, clamped to 0–100 and rounded to two decimals
    /// to match `numeric(5,2)` in the database.
    static func percent(fromTotalProgression progression: Double?) -> Double? {
        guard let progression, progression.isFinite else { return nil }
        let percent = min(100, max(0, progression * 100))
        return (percent * 100).rounded() / 100
    }

    func shouldSync(
        percent: Double,
        lastSyncedPercent: Double?,
        lastSyncedAt: Date?,
        now: Date = Date(),
        force: Bool = false
    ) -> Bool {
        guard let last = lastSyncedPercent else { return percent > 0 }
        if percent <= last { return false }
        if force { return true }
        if percent >= 100 { return true }
        if abs(percent - last) >= minimumStep { return true }
        if let lastSyncedAt, now.timeIntervalSince(lastSyncedAt) >= minimumInterval { return true }
        return false
    }
}
