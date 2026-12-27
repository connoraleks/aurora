import Foundation

/// Tells reading from browsing, so a peek at the last chapter or the notes doesn't move the
/// reader's saved place, shelf percent or spoiler gate (progress only ever syncs forward,
/// so a synced peek could never be undone).
///
/// A jump (contents, a link) further than `jumpThreshold` points from where the reader is
/// reading starts browsing. Browsing ends when the reader comes back near their place, or
/// turns `turnsToResume` pages in the new place, which means they're reading there now.
struct BrowsingGuard: Equatable {
    var jumpThreshold = 2.0
    var turnsToResume = 3
    private(set) var turnsSinceJump: Int?

    /// For a comic, where one page can be several points: two pages on is still reading.
    static func comic(pageCount: Int) -> BrowsingGuard {
        var guardrail = BrowsingGuard()
        guard pageCount > 1 else { return guardrail }
        guardrail.jumpThreshold = max(guardrail.jumpThreshold, 2.01 / Double(pageCount - 1) * 100)
        return guardrail
    }

    var isBrowsing: Bool { turnsSinceJump != nil }

    /// Records a move and says whether it counts as reading (so it may be saved and synced).
    mutating func record(percent: Double, readingPercent: Double, isJump: Bool) -> Bool {
        let nearPlace = abs(percent - readingPercent) <= jumpThreshold
        if isJump {
            turnsSinceJump = nearPlace ? nil : 0
            return nearPlace
        }
        guard let turns = turnsSinceJump else { return true }
        if nearPlace || turns + 1 >= turnsToResume {
            turnsSinceJump = nil
            return true
        }
        turnsSinceJump = turns + 1
        return false
    }
}
