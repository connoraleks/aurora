import Foundation
import Supabase

/// What the phone asks our database about lending. Files never come this way.
protocol LendingDesk {
    func fileLending() async throws -> BookLending.Mine
    /// Nil when the computer was disconnected.
    func ticket(computer: UUID) async throws -> BookLending.Ticket?
    /// Nil when the loan is over. From then on this phone may have the file.
    func ticket(loan: UUID, phone: UUID) async throws -> BookLending.Ticket?
    /// The file is gone from this phone.
    func giveBack(loan: UUID, phone: UUID) async throws
    func forget(computer: UUID) async throws
}

private enum LendingCalls {
    struct None: Encodable, Sendable {}
    struct Server: Encodable, Sendable { let p_server: UUID }
    struct Club: Encodable, Sendable { let p_club: UUID }
    struct LoanOnly: Encodable, Sendable { let p_loan: UUID }
    struct LoanAndPhone: Encodable, Sendable { let p_loan: UUID, p_phone: UUID }
    struct FileAndClub: Encodable, Sendable { let p_file: UUID, p_club: UUID }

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

    /// The code to type on the computer, good for 15 minutes.
    func computerCode() async throws -> String { try await lend("start_book_server_code", LendingCalls.None()) }

    func ticket(computer: UUID) async throws -> BookLending.Ticket? { try await lend("my_book_server_ticket", LendingCalls.Server(p_server: computer)) }

    func forget(computer: UUID) async throws { try await tell("forget_book_server", LendingCalls.Server(p_server: computer)) }

    func ticket(loan: UUID, phone: UUID) async throws -> BookLending.Ticket? { try await lend("loan_ticket", LendingCalls.LoanAndPhone(p_loan: loan, p_phone: phone)) }

    func giveBack(loan: UUID, phone: UUID) async throws { try await tell("return_book_file", LendingCalls.LoanAndPhone(p_loan: loan, p_phone: phone)) }

    // MARK: A club's

    func clubFiles(clubId: UUID) async throws -> BookLending.ClubFiles { try await lend("club_book_files", LendingCalls.Club(p_club: clubId)) }

    /// Returns the loan.
    func borrow(file: UUID, clubId: UUID) async throws -> UUID { try await lend("borrow_book_file", LendingCalls.FileAndClub(p_file: file, p_club: clubId)) }

    func askBack(loan: UUID) async throws { try await tell("recall_book_file", LendingCalls.LoanOnly(p_loan: loan)) }

    /// - Parameter file: what the computer calls it (`PlaceBook.inside`).
    func shareFile(_ file: String, on computer: UUID, as bookId: UUID, format: BookLending.Format, copies: Int, clubId: UUID) async throws {
        struct Params: Encodable, Sendable {
            let p_club: UUID, p_server: UUID, p_file: String, p_book: UUID, p_format: String, p_copies: Int
        }
        let _: UUID = try await lend("share_book_file", Params(p_club: clubId, p_server: computer, p_file: file, p_book: bookId, p_format: format.rawValue, p_copies: copies))
    }

    func setCopies(_ copies: Int, file: UUID) async throws {
        struct Params: Encodable, Sendable { let p_file: UUID, p_copies: Int }
        try await tell("set_shared_copies", Params(p_file: file, p_copies: copies))
    }

    func stopSharing(file: UUID, clubId: UUID) async throws { try await tell("stop_sharing_file", LendingCalls.FileAndClub(p_file: file, p_club: clubId)) }
}
