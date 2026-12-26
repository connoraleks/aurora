import SwiftUI

/// What stands on a club's shelf and where everyone is in it: shared by the page, the sheet a book
/// opens and "Add a free book".
@MainActor @Observable
final class ClubShelfModel {
    let api: AuroraAPI
    let clubId: UUID
    private(set) var club: AuroraAPI.ClubDetail?
    private(set) var free: [ClubShelfBook] = []
    private(set) var copies: [ClubShelf.Copy] = []
    private(set) var me: UUID?
    private(set) var loaded = false
    var error: String?

    init(api: AuroraAPI, clubId: UUID) {
        self.api = api
        self.clubId = clubId
    }

    /// The club's current book first, then what's up next.
    var reads: [ClubBook] { (club?.current.map { [$0] } ?? []) + (club?.upNext ?? []) }

    func load() async {
        do {
            async let clubTask = api.club(clubId)
            async let freeTask = api.clubShelf(clubId: clubId)
            me = try? await api.currentUserId()
            let found = try await clubTask
            free = try await freeTask
            club = found
            let books = Set(reads.map(\.bookId)).union(free.map(\.id))
            copies = (try? await api.shelfCopies(bookIds: Array(books), userIds: found?.members.map(\.userId) ?? [])) ?? copies
        } catch {
            if Task.isCancelled { return }
            if !loaded { self.error = "Couldn't load the club shelf. Pull to try again." }
        }
        loaded = true
    }

    /// Your own place in a book.
    func mine(_ bookId: UUID) -> ClubShelf.Copy? {
        copies.first { $0.bookId == bookId && $0.userId == me }
    }

    /// The other members reading it now, by name.
    func readers(of bookId: UUID) -> [String] {
        copies.filter { $0.bookId == bookId && $0.status == "reading" && $0.userId != me }.map { club?.name(of: $0.userId) ?? "Member" }
    }

    func member(_ userId: UUID) -> ClubMember? { club?.members.first { $0.userId == userId } }

    /// Whoever added a free book can take it off again, and so can an admin.
    func canRemove(_ book: ClubShelfBook) -> Bool {
        (me != nil && book.addedBy == me) || club?.myRole.isAdmin == true
    }

    func remove(_ bookId: UUID) async throws {
        try await api.removeFromClubShelf(clubId: clubId, bookId: bookId)
        free.removeAll { $0.id == bookId }
    }
}
