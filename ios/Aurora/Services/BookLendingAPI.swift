import Foundation
import Supabase

/// What the phone asks our database about lending. Files never come this way.
protocol LendingDesk {
    func fileLending() async throws -> BookLending.Mine
    /// Takes a copy of a book, a clubmate's or one of the reader's own that they share. For one this
    /// phone has offline it only says again where it is.
    func openFile(_ file: UUID, phone: UUID) async throws -> BookLending.Answer
    /// It's still open here. The answer says when it has to close.
    func keepOpen(_ file: UUID, phone: UUID) async throws -> BookLending.Answer
    func closeFile(_ file: UUID, phone: UUID) async throws
    /// With its owner's yes. From then on this phone may have the file, and its days run.
    func takeOffline(_ file: UUID, phone: UUID) async throws -> BookLending.Answer
    /// The file is gone from this phone.
    func giveBack(_ file: UUID, phone: UUID) async throws
    /// Lends a book that is in the reader's iCloud to a club.
    func shareFile(_ book: BookLending.Sharing, at address: URL) async throws
    /// The reader's books that clubs may open, also those they can't right now.
    func sharedBooks() async throws -> [BookLending.SharedBook]
    /// Takes a book back from a club, or from every club.
    func stopSharing(file: UUID, clubId: UUID?) async throws
}

private enum LendingCalls {
    struct None: Encodable, Sendable {}
    struct Club: Encodable, Sendable { let p_club: UUID }
    struct FileOnly: Encodable, Sendable { let p_file: UUID }
    struct FileAndPhone: Encodable, Sendable { let p_file: UUID, p_phone: UUID }
    struct FileAndClub: Encodable, Sendable { let p_file: UUID, p_club: UUID? }

    /// The database's refusals say what happened; any other failure stays what it is.
    static func inWords(_ error: Error) -> Error {
        guard let refusal = error as? PostgrestError, let words = BookLending.explained(refusal.message) else { return error }
        return SocialError.message(words)
    }
}

extension AuroraAPI: LendingDesk {
    private func lend<T: Decodable>(_ function: String, _ params: some Encodable & Sendable) async throws -> T {
        do { return try await client.rpc(function, params: params).execute().value } catch { throw LendingCalls.inWords(error) }
    }

    private func tell(_ function: String, _ params: some Encodable & Sendable) async throws {
        do { try await client.rpc(function, params: params).execute() } catch { throw LendingCalls.inWords(error) }
    }

    // MARK: Yours

    func fileLending() async throws -> BookLending.Mine { try await lend("my_book_lending", LendingCalls.None()) }

    func shareFile(_ book: BookLending.Sharing, at address: URL) async throws {
        struct Params: Encodable, Sendable {
            let p_club: UUID, p_key: UUID, p_url: String, p_book: UUID, p_format: String, p_copies: Int
        }
        let _: UUID = try await lend("share_book_file", Params(p_club: book.clubId, p_key: book.key, p_url: address.absoluteString, p_book: book.bookId,
                                                               p_format: book.format.rawValue, p_copies: book.copies))
    }

    func sharedBooks() async throws -> [BookLending.SharedBook] { try await lend("my_shared_books", LendingCalls.None()) }

    func stopSharing(file: UUID, clubId: UUID?) async throws { try await tell("stop_sharing_file", LendingCalls.FileAndClub(p_file: file, p_club: clubId)) }

    // MARK: Open books

    func openFile(_ file: UUID, phone: UUID) async throws -> BookLending.Answer { try await lend("open_book_file", LendingCalls.FileAndPhone(p_file: file, p_phone: phone)) }

    func keepOpen(_ file: UUID, phone: UUID) async throws -> BookLending.Answer { try await lend("keep_book_open", LendingCalls.FileAndPhone(p_file: file, p_phone: phone)) }

    func closeFile(_ file: UUID, phone: UUID) async throws { try await tell("close_book_file", LendingCalls.FileAndPhone(p_file: file, p_phone: phone)) }

    func takeOffline(_ file: UUID, phone: UUID) async throws -> BookLending.Answer { try await lend("take_book_offline", LendingCalls.FileAndPhone(p_file: file, p_phone: phone)) }

    func giveBack(_ file: UUID, phone: UUID) async throws { try await tell("return_book_file", LendingCalls.FileAndPhone(p_file: file, p_phone: phone)) }

    // MARK: A club's

    func clubFiles(clubId: UUID) async throws -> BookLending.ClubFiles { try await lend("club_book_files", LendingCalls.Club(p_club: clubId)) }

    /// "Can I borrow this for 3 days?"
    func askForOffline(_ file: UUID, days: Int) async throws {
        struct Params: Encodable, Sendable { let p_file: UUID, p_days: Int }
        try await tell("ask_for_offline", Params(p_file: file, p_days: days))
    }

    func cancelOfflineRequest(_ file: UUID) async throws { try await tell("cancel_offline_request", LendingCalls.FileOnly(p_file: file)) }

    /// The owner's answer.
    func answer(_ request: UUID, yes: Bool) async throws {
        struct Params: Encodable, Sendable { let p_request: UUID, p_yes: Bool }
        try await tell("answer_offline_request", Params(p_request: request, p_yes: yes))
    }

    func askBack(_ file: UUID, from reader: UUID) async throws {
        struct Params: Encodable, Sendable { let p_file: UUID, p_reader: UUID }
        try await tell("ask_for_file_back", Params(p_file: file, p_reader: reader))
    }

    func setCopies(_ copies: Int, file: UUID) async throws {
        struct Params: Encodable, Sendable { let p_file: UUID, p_copies: Int }
        try await tell("set_shared_copies", Params(p_file: file, p_copies: copies))
    }
}
