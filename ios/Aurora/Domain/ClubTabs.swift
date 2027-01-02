import Foundation

/// A club's page in three tabs under one header (Connor's pick, 2027-01-01): Reading is the book
/// and what waits for you, Shelf what the club read together, Members who is in it. The header has
/// the club's books across it, as a profile has its reader's (CoverBanner). Mirrors
/// src/domain/club-tabs.ts, whose test reads the words here; ClubTabsTests repeats its cases.
enum ClubTab: CaseIterable, Identifiable {
    case reading, shelf, members

    var id: Self { self }

    var label: String {
        switch self {
        case .reading: "Reading"
        case .shelf: "Shelf"
        case .members: "Members"
        }
    }
}

enum ClubTabs {
    /// What waits for you on Reading, as a count on its tab while another one is open.
    static func readingWaits(chat: Int, yourVote: Bool, comments: Int, reports: Int) -> Int {
        chat + (yourVote ? 1 : 0) + comments + reports
    }

    /// The covers across the header: what the club read together (latest first), the book it's
    /// reading and the ones up next, then books its members have in common until it has enough of
    /// its own. Only books with a cover, none twice in any edition. Empty when there are too few to
    /// fill a row.
    static func banner(finished: [SpaceBook] = [], current: SpaceBook? = nil, upNext: [SpaceBook] = [], shared: [SpaceBook] = []) -> [SpaceBook] {
        var ids: Set<UUID> = [], titles: Set<String> = []
        let picked = (finished + [current].compactMap { $0 } + upNext + shared).filter { book in
            let title = ClubRoom.titleKey(book.title)
            guard book.coverUrl?.isEmpty == false, !ids.contains(book.id), !titles.contains(title) else { return false }
            ids.insert(book.id)
            titles.insert(title)
            return true
        }
        return picked.count < FavoriteBooks.bannerMin ? [] : Array(picked.prefix(FavoriteBooks.bannerMax))
    }

    /// Since when the club reads together, when that was before it came to Book Worms: the month of
    /// the first book it has a date for. No month when somebody wasn't sure of it. Nil when the club
    /// itself is as old. `madeOn` is the day the club was made here ("2026-12-10").
    static func readingTogetherSince(_ finished: [ClubPastBooks.When], madeOn: String) -> ClubPastBooks.When? {
        guard let year = finished.compactMap(\.year).min() else { return nil }
        let months = finished.filter { $0.year == year }.map(\.month)
        let month = months.contains(nil) ? nil : months.compactMap { $0 }.min()
        let madeYear = Int(madeOn.prefix(4)) ?? 0, madeMonth = Int(madeOn.dropFirst(5).prefix(2)) ?? 0
        guard year < madeYear || (year == madeYear && (month ?? 12) < madeMonth) else { return nil }
        return ClubPastBooks.When(year: year, month: month)
    }

    /// The same among the club's numbers: 2024, "since March".
    static func sinceStat(_ since: ClubPastBooks.When) -> BigNumber? {
        guard let year = since.year else { return nil }
        let month = since.month.flatMap { ClubPastBooks.months.indices.contains($0 - 1) ? ClubPastBooks.months[$0 - 1] : nil }
        return BigNumber(value: year, label: month.map { "since \($0)" } ?? "first book", text: String(year))
    }

    /// The row to the club's Books page: what's up next, or how many it has finished.
    static func booksRow(upNext: String?, finished: Int) -> (title: String, status: String) {
        upNext.map { ("Up next", $0) } ?? ("Books", ClubHub.books(upNext: nil, finished: finished))
    }

    /// Under Leaderboard: "Ana read on 5 days this week". `board` is ranked; `nameOf` says "You" for the viewer.
    static func leaderLine(_ board: [BoardRow], nameOf: (UUID) -> String) -> String {
        guard let first = board.first, first.daysThisWeek > 0 else { return nobodyYet }
        return "\(nameOf(first.userId)) read on \(Words.counted(first.daysThisWeek, "day")) this week"
    }

    // MARK: Words

    /// The tabs themselves, for VoiceOver.
    static let tabs = "Club page"
    static let readTogether = "Read together"
    static let leaderboard = "Leaderboard"
    static let nobodyYet = "Nobody has read yet this week"
    static let library = "Club library"
}
