import Foundation

/// What the catalogs know of a series (/api/v1/series/books).
struct SeriesPage: Decodable {
    let author: String?
    /// Its books, tagged like book search results.
    var books: [BookCandidate]
}

extension AuroraAPI {
    /// Book series whose name or author fits the words, best first (up to 8).
    func searchSeries(_ query: String) async throws -> [SeriesSummary] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= SearchMatch.minLookup else { return [] }
        struct Body: Decodable { let results: [SeriesSummary] }
        return try JSONDecoder().decode(Body.self, from: try await webRequest("api/v1/series/search", query: [URLQueryItem(name: "q", value: q)])).results
    }

    /// The books of a series beyond your own shelf.
    func seriesPage(name: String, author: String?) async throws -> SeriesPage {
        var query = [URLQueryItem(name: "name", value: name)]
        if let author { query.append(URLQueryItem(name: "author", value: author)) }
        return try JSONDecoder().decode(SeriesPage.self, from: try await webRequest("api/v1/series/books", query: query))
    }

    /// Puts books of a series on Want to read, a few at a time; one you have already stays where
    /// it is. Returns each added book's id, by candidate id: one that can't be saved is left out,
    /// and only when none could does it throw.
    func addSeries(_ books: [BookCandidate]) async throws -> [String: UUID] {
        var added: [String: UUID] = [:]
        var failure: Error?
        for start in stride(from: 0, to: books.count, by: 4) {
            await withTaskGroup(of: (String, Result<UUID, Error>).self) { group in
                for book in books[start ..< min(start + 4, books.count)] {
                    group.addTask {
                        do {
                            let bookId = try await self.upsertBook(book)
                            try await self.shelve(bookId: bookId, status: "want_to_read", pages: book.pageCount, via: .series)
                            return (book.id, .success(bookId))
                        } catch {
                            return (book.id, .failure(error))
                        }
                    }
                }
                for await (id, result) in group {
                    switch result {
                    case .success(let bookId): added[id] = bookId
                    case .failure(let error): failure = error
                    }
                }
            }
        }
        if added.isEmpty, let failure { throw failure }
        return added
    }
}
