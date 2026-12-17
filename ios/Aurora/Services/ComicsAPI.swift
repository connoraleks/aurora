import Foundation
import Supabase

/// Comic search and catch-up through the website (which talks to Metron, the open comic
/// database), plus the comic details of a catalog book. Mirrors src/lib/comics.ts.
extension AuroraAPI {
    private func comicsRequest(_ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> Data {
        let token = try await client.auth.session.accessToken
        var components = URLComponents(url: AppConfig.webURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200 ..< 300).contains(http.statusCode) else {
            struct Failure: Decodable { let error: String }
            if let failure = try? JSONDecoder().decode(Failure.self, from: data), http.statusCode != 401 {
                throw SocialError.message(failure.error)
            }
            throw URLError(.badServerResponse)
        }
        return data
    }

    /// Series matching the words, plus the typed issue ("Saga 12").
    func searchComics(_ query: String) async throws -> (series: [ComicSeries], issues: [ComicIssue]) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return ([], []) }
        struct Body: Decodable {
            let series: [ComicSeries]
            let issues: [ComicIssue]
        }
        let body = try JSONDecoder().decode(Body.self, from: try await comicsRequest("api/v1/comics/search", query: [URLQueryItem(name: "q", value: q)]))
        return (body.series, body.issues)
    }

    /// A page of a series' issues, in reading order, and the ones a trade on the reader's
    /// shelf already collects (Metron id → that trade's title).
    func comicSeriesIssues(_ series: ComicSeries, page: Int) async throws -> (issues: [ComicIssue], hasMore: Bool, inTrades: [String: String]) {
        struct Body: Decodable {
            let issues: [ComicIssue]
            let hasMore: Bool
            let inTrades: [String: String]?
        }
        let data = try await comicsRequest("api/v1/comics/series/\(series.metronSeriesId)", query: [
            URLQueryItem(name: "name", value: series.name),
            URLQueryItem(name: "kind", value: series.kind.rawValue),
            URLQueryItem(name: "page", value: String(page)),
        ])
        let body = try JSONDecoder().decode(Body.self, from: data)
        return (body.issues, body.hasMore, body.inTrades ?? [:])
    }

    /// Saves a Metron issue in the catalog with its details; returns its book id, page count,
    /// and for a trade how many of the issues it collects the reader already read.
    func addComic(_ issue: ComicIssue) async throws -> (bookId: UUID, pageCount: Int?, collects: CollectsProgress?) {
        struct Body: Decodable {
            let bookId: UUID
            let pageCount: Int?
            let collects: CollectsProgress?
        }
        let body = try JSONDecoder().decode(Body.self, from: try await comicsRequest("api/v1/comics/add", body: try JSONEncoder().encode(issue)))
        return (body.bookId, body.pageCount, body.collects)
    }

    /// A trade's single issues and how many the reader has read, for its book page, whether the
    /// trade came from comic search (Metron) or the Books tab (the website links those through
    /// the Grand Comics Database). Nil for anything else (or before those migrations are live).
    /// When Metron didn't know the issues there's only the label, and nothing to count.
    func comicCollects(bookId: UUID) async -> CollectsProgress? {
        struct Row: Decodable {
            let collects_metron_ids: [String]?
            let collects_label: String?
            var gcd_id: String? = nil
        }
        let query = { (columns: String) async throws -> Row in
            try await self.client.from("books")
                .select(columns)
                .eq("id", value: bookId.uuidString)
                .single()
                .execute()
                .value
        }
        var found = try? await query("collects_metron_ids, collects_label, gcd_id")
        if found == nil { found = try? await query("collects_metron_ids, collects_label") }
        guard let row = found, let label = row.collects_label, !label.isEmpty else { return nil }
        let ids = row.collects_metron_ids ?? []
        guard !ids.isEmpty, let me = try? await currentUserId() else {
            return CollectsProgress(label: label, total: ids.count, read: 0, gcdId: row.gcd_id)
        }
        struct Read: Decodable { let book_id: UUID }
        let read: [Read] = (try? await client.from("user_books")
            .select("book_id, books!inner(metron_id)")
            .eq("user_id", value: me.uuidString)
            .eq("status", value: "finished")
            .in("books.metron_id", values: Array(ids.prefix(300)))
            .execute()
            .value) ?? []
        return CollectsProgress(label: label, total: ids.count, read: read.count, gcdId: row.gcd_id)
    }

    /// Marks every issue of the book's series up to `through` read (as past reads).
    func catchUpComics(bookId: UUID, through: Double, finishedOn day: String?) async throws -> Int {
        let comic = try await comicDetails(bookId: bookId)
        guard let comic, let seriesId = comic.metronSeriesId, let name = comic.seriesName else {
            throw SocialError.message("This comic isn't linked to a series.")
        }
        struct Request: Encodable {
            let metronSeriesId: String
            let seriesName: String
            let kind: String
            let through: Double
            let finishedOn: String?
        }
        struct Body: Decodable { let marked: Int }
        let payload = try JSONEncoder().encode(Request(metronSeriesId: seriesId, seriesName: name, kind: comic.kind.rawValue, through: through, finishedOn: day))
        let marked = try JSONDecoder().decode(Body.self, from: try await comicsRequest("api/v1/comics/catch-up", body: payload)).marked
        // One signal for the catch-up, however many issues it marked (like the website).
        if marked > 0 { UsageStats.bookAdded(status: "finished", via: .series, comic: true) }
        return marked
    }

    /// Adds a whole series in one step: every issue as read (on `finishedOn`, or no date) or on
    /// Want to read. Issues already in the library stay as they are. Returns how many changed.
    func addComicSeries(_ series: ComicSeries, status: SeriesAddStatus, finishedOn day: String?) async throws -> Int {
        struct Request: Encodable {
            let metronSeriesId: String
            let seriesName: String
            let kind: String
            let status: String
            let finishedOn: String?
        }
        struct Body: Decodable { let marked: Int }
        let payload = try JSONEncoder().encode(Request(
            metronSeriesId: series.metronSeriesId,
            seriesName: series.name,
            kind: series.kind.rawValue,
            status: status.rawValue,
            finishedOn: status == .finished ? day : nil
        ))
        let added = try JSONDecoder().decode(Body.self, from: try await comicsRequest("api/v1/comics/catch-up", body: payload)).marked
        // One signal for the series, however many issues it added (like the website).
        if added > 0 { UsageStats.bookAdded(status: status.rawValue, via: .series, comic: true) }
        return added
    }

    /// A catalog book's comic details, or nil for a prose book (or before the comics migration).
    func comicDetails(bookId: UUID) async throws -> BookComic? {
        async let rows = comicRows(bookId: bookId)
        async let mine = bookAddedByMe(bookId: bookId)
        guard var row = await rows.first, row.comicKind != nil else { return nil }
        row.addedByMe = await mine
        return row
    }

    private func comicRows(bookId: UUID) async -> [BookComic] {
        (try? await client
            .from("books")
            .select("comic_kind, issue_number, metron_series_id, series_name, series_position")
            .eq("id", value: bookId.uuidString)
            .limit(1)
            .execute()
            .value) ?? []
    }

    /// Whether the signed-in reader added this book. Who added it isn't for other readers to see.
    private func bookAddedByMe(bookId: UUID) async -> Bool {
        struct Params: Encodable { let p_book: UUID }
        let mine: Bool? = try? await client.rpc("book_added_by_me", params: Params(p_book: bookId)).execute().value
        return mine ?? false
    }

    /// Says what kind of comic a book is (a graphic novel found by ISBN, say).
    func setComicKind(bookId: UUID, kind: ComicKind) async throws {
        struct Params: Encodable {
            let p_book: UUID
            let p_kind: String
        }
        do {
            try await client.rpc("set_book_comic_kind", params: Params(p_book: bookId, p_kind: kind.rawValue)).execute()
        } catch {
            throw SocialError.message("Someone already set what kind of book this is.")
        }
    }
}

/// The comic columns of a catalog book.
struct BookComic: Decodable, Hashable {
    let comicKind: ComicKind?
    let issueNumber: String?
    let metronSeriesId: String?
    let seriesName: String?
    let seriesPosition: Double?
    /// Whoever added the book (only they can change its kind once set). Not decoded: it comes
    /// from book_added_by_me().
    var addedByMe = false

    var kind: ComicKind { comicKind ?? .issue }

    enum CodingKeys: String, CodingKey {
        case comicKind = "comic_kind"
        case issueNumber = "issue_number"
        case metronSeriesId = "metron_series_id"
        case seriesName = "series_name"
        case seriesPosition = "series_position"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        comicKind = try c.decodeIfPresent(ComicKind.self, forKey: .comicKind)
        issueNumber = try c.decodeIfPresent(String.self, forKey: .issueNumber)
        metronSeriesId = try c.decodeIfPresent(String.self, forKey: .metronSeriesId)
        seriesName = try c.decodeIfPresent(String.self, forKey: .seriesName)
        // numeric arrives as a number or a string, depending on the client.
        if let d = try? c.decodeIfPresent(Double.self, forKey: .seriesPosition) {
            seriesPosition = d
        } else if let s = try? c.decodeIfPresent(String.self, forKey: .seriesPosition) {
            seriesPosition = Double(s)
        } else {
            seriesPosition = nil
        }
    }
}
