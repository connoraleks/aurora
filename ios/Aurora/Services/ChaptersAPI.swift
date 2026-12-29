import Foundation
import Supabase

/// An Audible edition from the website's catalog search.
struct AudibleEdition: Decodable, Identifiable, Hashable {
    let asin: String
    let title: String
    let authors: [String]
    let narrators: [String]
    let runtimeSeconds: Int?
    var id: String { asin }
}

/// The book's chapter lists, and logging progress in any format.
extension AuroraAPI {
    /// A book's text and audio chapter lists (shared metadata; anyone signed in can read them).
    func chapterLists(bookId: UUID) async throws -> (lists: Chapters.Lists, textSource: String?, audioSource: String?, audibleAsin: String?) {
        struct Row: Decodable {
            let kind: String
            let title: String
            let start_percent: Double?
            let start_seconds: Int?
        }
        struct BookInfo: Decodable {
            let audio_seconds: Int?
            let text_chapters_source: String?
            let audio_chapters_source: String?
            let audible_asin: String?
        }
        async let rowsTask: [Row] = client
            .from("book_chapters")
            .select("kind, title, start_percent, start_seconds")
            .eq("book_id", value: bookId.uuidString)
            .order("idx")
            .execute()
            .value
        async let infoTask: [BookInfo] = client
            .from("books")
            .select("audio_seconds, text_chapters_source, audio_chapters_source, audible_asin")
            .eq("id", value: bookId.uuidString)
            .limit(1)
            .execute()
            .value
        let (rows, info) = try await (rowsTask, infoTask)
        let lists = Chapters.Lists(
            text: rows.filter { $0.kind == "text" }.map { .init(title: $0.title, startPercent: $0.start_percent ?? 0) },
            audio: rows.filter { $0.kind == "audio" }.map { .init(title: $0.title, startSeconds: $0.start_seconds ?? 0) },
            audioSeconds: info.first?.audio_seconds
        )
        return (lists, info.first?.text_chapters_source, info.first?.audio_chapters_source, info.first?.audible_asin)
    }

    /// Replaces the book's text chapter list with where each chapter starts in this EPUB.
    func shareTextChapters(bookId: UUID, chapters: [(title: String, startPercent: Double)]) async throws {
        struct Item: Encodable {
            let title: String
            let start: Double
        }
        struct Params: Encodable {
            let p_book: UUID
            let p_kind: String
            let p_chapters: [Item]
            let p_source: String
        }
        let items = chapters.map { Item(title: String($0.title.prefix(200)), start: ($0.startPercent * 1000).rounded() / 1000) }
        try await client
            .rpc("set_book_chapters", params: Params(p_book: bookId, p_kind: "text", p_chapters: items, p_source: "epub"))
            .execute()
    }

    /// Remembers how long the listener's own audiobook file is (their copy's length).
    func setListeningLength(entryId: UUID, seconds: Int) async throws {
        try await client
            .from("user_books")
            .update(["total_seconds": seconds])
            .eq("id", value: entryId.uuidString)
            .execute()
    }

    /// With `failure`, a refusal is told in the website's own words, or in those when it sent none.
    func webRequest(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil, failure: String? = nil) async throws -> Data {
        let token = try await client.auth.session.accessToken
        var components = URLComponents(url: AppConfig.webURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        // The website picks covers and editions in the reader's language.
        request.setValue(Locale.preferredLanguages.prefix(3).joined(separator: ", "), forHTTPHeaderField: "Accept-Language")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            guard let failure else { throw URLError(.badServerResponse) }
            struct Refusal: Decodable { let error: String }
            // A sentence for the reader; "bad_request" and the like are for the app.
            let said = (try? JSONDecoder().decode(Refusal.self, from: data))?.error
            throw SocialError.message(said.flatMap { $0.contains(" ") ? $0 : nil } ?? failure)
        }
        return data
    }

    /// Audible editions matching a search, or the pasted link's ASIN.
    func searchAudible(bookId: UUID, query: String) async throws -> [AudibleEdition] {
        struct Response: Decodable { let results: [AudibleEdition] }
        let data = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/audible", query: [URLQueryItem(name: "q", value: query)])
        return try JSONDecoder().decode(Response.self, from: data).results
    }

    /// Saves an Audible edition's chapter times on the book.
    func useAudibleEdition(bookId: UUID, asin: String) async throws {
        let body = try JSONEncoder().encode(["asin": asin])
        _ = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/audible", method: "POST", body: body)
    }

    /// Saves a typed-in chapter list, one per line ("Chapter 3 | p. 40", "Chapter 3 | 1:02:03"),
    /// with the website's parser. An empty list clears it. Throws the website's message.
    func saveChapterList(bookId: UUID, kind: String, lines: String, totalPages: Int?, audioLength: String?) async throws -> Int {
        struct Body: Encodable {
            let kind: String
            let lines: String
            let totalPages: Int?
            let audioLength: String?
        }
        struct Reply: Decodable { let saved: Int? }
        let body = try JSONEncoder().encode(Body(kind: kind, lines: lines, totalPages: totalPages, audioLength: audioLength))
        let data = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/chapters", method: "POST", body: body,
                                        failure: "Couldn't save the chapters. Try again.")
        return (try? JSONDecoder().decode(Reply.self, from: data))?.saved ?? 0
    }

    /// Logs progress read or listened to outside the app, remembering the copy's size.
    /// `shownSpeed`: how fast an Audible screenshot said it was playing.
    func logManualProgress(
        entry: ShelfEntry,
        format: String,
        percent: Double,
        page: Int? = nil,
        positionSeconds: Int? = nil,
        totalPages: Int? = nil,
        totalSeconds: Int? = nil,
        chapter: String? = nil,
        note: String? = nil,
        minutes: Int? = nil,
        mode: UsageStats.ProgressMode,
        via: UsageStats.ProgressVia,
        shownSpeed: Double? = nil
    ) async throws {
        struct ShelfUpdate: Encodable {
            let format: String
            let total_pages: Int?
            let total_seconds: Int?

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(format, forKey: .format)
                try c.encodeIfPresent(total_pages, forKey: .total_pages)
                try c.encodeIfPresent(total_seconds, forKey: .total_seconds)
            }

            enum CodingKeys: String, CodingKey { case format, total_pages, total_seconds }
        }
        struct Event: Encodable {
            let user_book_id: UUID
            let format: String
            let percent: Double
            let page: Int?
            let position_seconds: Int?
            let chapter_label: String?
            let note: String?
            let source: String
            /// Time read (the reading timer, or typed); left out when nil.
            let minutes: Int?
            /// The speed an Audible screenshot showed; left out when there's none.
            let measured: ReadingMeasure.Sent?
        }
        // Only when the format or the copy's size changed: usually nothing did, and the
        // save is then one request (the insert below moves the shelf row along itself).
        let sameCopy = format == entry.format
            && (totalPages == nil || totalPages == entry.totalPages)
            && (totalSeconds == nil || totalSeconds == entry.totalSeconds)
        if !sameCopy {
            try await client
                .from("user_books")
                .update(ShelfUpdate(format: format, total_pages: totalPages, total_seconds: totalSeconds))
                .eq("id", value: entry.id.uuidString)
                .execute()
        }
        // Logged to the end finishes the book, so it can be taken back like any other finish.
        let finishes = ShelfUndo.finishes(logged: percent, from: entry.status)
        let point = finishes ? await shelfUndoPoint(entry.id) : nil
        try await client
            .from("progress_events")
            .insert(Event(
                user_book_id: entry.id, format: format, percent: Chapters.clamp(percent), page: page,
                position_seconds: positionSeconds, chapter_label: chapter.map { String($0.prefix(200)) },
                note: note.flatMap(Self.logNote),
                source: "manual",
                minutes: minutes.map { min(ReadingTimer.maxMinutes, max(1, $0)) },
                measured: ReadingMeasure.shown(speed: shownSpeed)
            ))
            .execute()
        UsageStats.progressLogged(format: format, mode: mode, via: via, finished: percent >= 100)
        // Logged to the end: the same finish moment as "I finished it".
        if percent >= 100 { await FinishMoment.shared.bookFinished(entry) }
        if finishes { await ShelfUndo.shared.moved(entry.id, to: "finished", from: point, api: self) }
    }
}
