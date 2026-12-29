import Foundation

/// Finish times and reading speed, as the database works them out. Who may be ranked and what is
/// private is decided there; a speed is only ever its own reader's. The website's is
/// src/lib/finish-times.ts.
extension AuroraAPI {
    /// You, your friends and your clubmates on this book: finished first, by days, then still reading.
    func finishTimes(bookId: UUID) async throws -> [FinishTime] {
        struct Params: Encodable { let p_book: UUID }
        return try await client.rpc("finish_times", params: Params(p_book: bookId)).execute().value
    }

    /// A club's finish times for one of its books; empty until the club has met about it.
    func clubFinishTimes(clubBookId: UUID) async throws -> [FinishTime] {
        struct Params: Encodable { let p_club_book: UUID }
        return try await client.rpc("club_finish_times", params: Params(p_club_book: clubBookId)).execute().value
    }

    /// Your pages an hour for each book, latest first, or for one book.
    func myReadingSpeeds(bookId: UUID? = nil) async throws -> [BookSpeed] {
        struct Params: Encodable { let p_book: UUID? }
        return try await client.rpc("my_reading_speeds", params: Params(p_book: bookId)).execute().value
    }

    /// Your quickest finished books, by pages a day.
    func myQuickestReads() async throws -> [QuickRead] {
        try await client.rpc("my_quickest_reads").execute().value
    }
}
