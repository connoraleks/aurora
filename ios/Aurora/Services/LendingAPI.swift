import Foundation
import Supabase

/// The lending shelf. Who sees which copy, who gets it next and whose progress shows is the
/// database's call; nothing here filters for privacy. No read throws: when one fails (or before
/// the migration is live) your own answer with nil, so what was there stays, and the rest with
/// nothing. Mirrors src/lib/lending.ts and the website's friends/lending/actions.ts.
extension AuroraAPI {
    private struct LoanParam: Encodable { let p_loan: UUID }

    private func lendingRows<T: Decodable>(_ request: () async throws -> [Lossy<T>]?) async -> [T]? {
        do {
            return (try await request() ?? []).compactMap(\.value)
        } catch {
            return nil
        }
    }

    /// Your copies on the lending shelf or out with a friend, with who waits for each.
    func myLending() async -> [MyCopy]? {
        await lendingRows { try await client.rpc("my_lending").execute().value }
    }

    /// Friends' books you have, and the ones you've asked for.
    func myBorrowing() async -> [Borrowing]? {
        await lendingRows { try await client.rpc("my_borrowing").execute().value }
    }

    /// What your friends would lend you: all of it, or only copies of one book (any edition).
    func friendsLending(bookId: UUID? = nil) async -> [FriendCopy] {
        struct Params: Encodable { let p_book: UUID? }
        return await lendingRows { try await client.rpc("friends_lending", params: Params(p_book: bookId)).execute().value } ?? []
    }

    /// Public domain books with a free edition, the ones in your library first.
    func freeToShare(limit: Int = 12) async -> [FreeToShareBook] {
        struct Params: Encodable { let p_limit: Int }
        return await lendingRows { try await client.rpc("free_to_share", params: Params(p_limit: limit)).execute().value } ?? []
    }

    /// Puts a copy of yours on the lending shelf, changes how you lend it, or takes it off.
    func setLending(copyId: UUID, on: Bool, remindDays: Int?, note: String) async throws {
        struct Params: Encodable {
            let p_user_book: UUID
            let p_on: Bool
            let p_remind_days: Int?
            let p_note: String?

            // "No date" is sent as null: left out, the function would take its four weeks.
            func encode(to encoder: Encoder) throws {
                enum Keys: String, CodingKey { case p_user_book, p_on, p_remind_days, p_note }
                var c = encoder.container(keyedBy: Keys.self)
                try c.encode(p_user_book, forKey: .p_user_book)
                try c.encode(p_on, forKey: .p_on)
                try c.encode(p_remind_days, forKey: .p_remind_days)
                try c.encode(p_note, forKey: .p_note)
            }
        }
        let params = Params(p_user_book: copyId, p_on: on, p_remind_days: remindDays, p_note: Self.loanWords(note, max: LendingRules.noteMax))
        try await loan { try await client.rpc("set_lending", params: params).execute() }
    }

    /// Asks a friend for their copy; when someone has it, this joins the waitlist.
    func askToBorrow(copyId: UUID, message: String) async throws {
        struct Params: Encodable { let p_user_book: UUID; let p_message: String? }
        let params = Params(p_user_book: copyId, p_message: Self.loanWords(message, max: LendingRules.messageMax))
        try await loan { try await client.rpc("ask_to_borrow", params: params).execute() }
    }

    /// "Lend it" or "Not now", to a friend who asked.
    func answerLoanRequest(_ id: UUID, lend: Bool) async throws {
        struct Params: Encodable { let p_loan: UUID; let p_lend: Bool }
        try await loan { try await client.rpc("answer_loan_request", params: Params(p_loan: id, p_lend: lend)).execute() }
    }

    /// Undo after "Not now": the friend is back where they were in line.
    func undoLoanNotNow(_ id: UUID) async throws {
        try await loan { try await client.rpc("undo_loan_not_now", params: LoanParam(p_loan: id)).execute() }
    }

    /// "Not now" to a friend who asked, with Undo for a few seconds.
    @MainActor
    func sayNotNow(_ id: UUID, shelf: ShelfModel) async throws {
        try await answerLoanRequest(id, lend: false)
        ShelfUndo.shared.show(Lending.saidNotNow) {
            try await self.undoLoanNotNow(id)
            await shelf.reloadLoans()
        }
    }

    /// Asks whoever has your book for it back, with a word if you like. It's yours until you lend it again.
    func askForBookBack(_ id: UUID, note: String) async throws {
        struct Params: Encodable { let p_loan: UUID; let p_note: String? }
        let params = Params(p_loan: id, p_note: Self.loanWords(note, max: LendingRules.messageMax))
        try await loan { try await client.rpc("ask_for_book_back", params: params).execute() }
    }

    /// Either of you says the book went back.
    func returnLoan(_ id: UUID) async throws {
        try await loan { try await client.rpc("return_loan", params: LoanParam(p_loan: id)).execute() }
    }

    /// Two more weeks with a book you borrowed.
    func keepLoanLonger(_ id: UUID) async throws {
        try await loan { try await client.rpc("keep_loan_longer", params: LoanParam(p_loan: id)).execute() }
    }

    /// Takes back your request, or leaves the waitlist.
    func cancelLoanRequest(_ id: UUID) async throws {
        try await loan { try await client.rpc("cancel_loan_request", params: LoanParam(p_loan: id)).execute() }
    }

    /// Your copy is home and you're done with it: friends can have it again.
    func readyToLend(copyId: UUID) async throws {
        struct Params: Encodable { let p_user_book: UUID }
        try await loan { try await client.rpc("ready_to_lend", params: Params(p_user_book: copyId)).execute() }
    }

    private static func loanWords(_ text: String, max: Int) -> String? {
        let words = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(max))
        return words.isEmpty ? nil : words
    }

    /// Runs one change, and puts what the database refused in its own words.
    private func loan(_ change: () async throws -> PostgrestResponse<Void>) async throws {
        do {
            _ = try await change()
        } catch let error as PostgrestError {
            throw SocialError.message(Lending.problem(message: error.message, hint: error.hint))
        }
    }
}
