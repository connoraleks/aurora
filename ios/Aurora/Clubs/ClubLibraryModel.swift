import SwiftUI

/// What stands in a club's library and where everyone is in it: shared by the page, the sheet a book
/// opens and "Add a free book".
@MainActor @Observable
final class ClubLibraryModel {
    let api: AuroraAPI
    let clubId: UUID
    private(set) var club: AuroraAPI.ClubDetail?
    private(set) var free: [ClubLibraryBook] = []
    private(set) var copies: [ClubLibrary.Copy] = []
    /// The books members lend each other, and whether this club does that at all.
    private(set) var lending = BookLending.ClubFiles()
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
            async let freeTask = api.clubLibrary(clubId: clubId)
            async let lendingTask = api.clubFiles(clubId: clubId)
            me = try? await api.currentUserId()
            let found = try await clubTask
            free = try await freeTask
            club = found
            // The rest of the page doesn't wait on it, or go without it.
            lending = (try? await lendingTask) ?? lending
            let books = Set(reads.map(\.bookId)).union(free.map(\.id)).union(lending.files.map(\.book.id))
            copies = (try? await api.libraryCopies(bookIds: Array(books), userIds: found?.members.map(\.userId) ?? [])) ?? copies
        } catch {
            if Task.isCancelled { return }
            if !loaded { self.error = "Couldn't load the club library. Pull to try again." }
        }
        loaded = true
    }

    /// Your own place in a book.
    func mine(_ bookId: UUID) -> ClubLibrary.Copy? {
        copies.first { $0.bookId == bookId && $0.userId == me }
    }

    /// The files of a book that can be borrowed, the one you have first.
    func files(of bookId: UUID) -> [BookLending.File] {
        let found = lending.files.filter { $0.book.id == bookId }
        return found.filter { BookLending.hasIt($0, me: me) != nil } + found.filter { BookLending.hasIt($0, me: me) == nil }
    }

    /// The books to borrow, each once, newest first.
    var toBorrow: [BookLending.File.Book] {
        var seen = Set<UUID>()
        return lending.files.map(\.book).filter { seen.insert($0.id).inserted }
    }

    /// The other members reading it now, by name.
    func readers(of bookId: UUID) -> [String] {
        copies.filter { $0.bookId == bookId && $0.status == "reading" && $0.userId != me }.map { club?.name(of: $0.userId) ?? "Member" }
    }

    func member(_ userId: UUID) -> ClubMember? { club?.members.first { $0.userId == userId } }

    /// Whoever added a free book can take it off again, and so can an admin.
    func canRemove(_ book: ClubLibraryBook) -> Bool {
        (me != nil && book.addedBy == me) || club?.myRole.isAdmin == true
    }

    func remove(_ bookId: UUID) async throws {
        try await api.removeFromClubLibrary(clubId: clubId, bookId: bookId)
        free.removeAll { $0.id == bookId }
    }
}
