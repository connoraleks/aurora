import Foundation

/// Your own books in "Add books" on an open shelf (libraryPicks in src/domain/add-to-shelf.ts,
/// with the same cases tested).
enum AddToShelf {
    /// How many of your books show before you type. Typing finds the rest.
    static let shown = 30

    /// Before you type: the ones that weren't on the shelf when it opened, latest first, and they
    /// stay put as you add them. Typed: every book of yours that fits, on the shelf or not, so a
    /// book that's there already says so. `fromCatalog` are books added a moment ago from the
    /// results under these: they keep their row there.
    static func picks(_ query: String, in entries: [ShelfEntry], opened: Set<UUID>, fromCatalog: Set<UUID>) -> [ShelfEntry] {
        let mine = entries.filter { !fromCatalog.contains($0.id) }
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).count >= SearchMatch.minQuery else {
            return Array(mine.filter { !opened.contains($0.id) }.prefix(shown))
        }
        return SearchMatch.library(query, in: mine)
    }
}
