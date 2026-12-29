import Foundation
import Supabase

/// A book on the reader's Aurora shelf (`user_books` joined with `books`).
struct ShelfEntry: Codable, Identifiable, Hashable {
    let id: UUID
    let bookId: UUID
    var status: String
    /// How the reader reads it (a `ReadingFormat`); nil when they haven't said.
    var format: String?
    let progressPercent: Double
    /// Size of the reader's own copy, remembered from earlier logs.
    let totalPages: Int?
    let totalSeconds: Int?
    var rating: Int?
    let review: String?
    let reviewHasSpoilers: Bool
    let moods: [String]
    let pace: String?
    /// YYYY-MM-DD; nil for a book read so long ago the reader doesn't remember when.
    let finishedOn: String?
    /// YYYY-MM-DD the reader started it; nil when it was never "reading" here.
    var startedOn: String?
    /// Hides club discussion past the reader's position.
    let spoilerShield: Bool
    /// When the entry last changed, for "recently updated" sorting.
    let updatedAt: String
    let book: Book
    /// The reader's own cover art for this copy (nil: the book's cover).
    var ownCoverUrl: String?
    /// The reader's series fix for this copy: nil = the book's, "" = not in a series.
    var seriesName: String?
    var seriesPosition: Double?
    /// The series it's named after (SeriesShelf.titleSeries), worked out for the whole library
    /// after each load; not stored.
    var titleSeries: TitleSeries? = nil
    /// The reader's own genre for this copy (a slug of Genres); nil = the book's.
    var genre: String? = nil
    /// When the reader was last in it (read in the app, logged, started); Home leads with the
    /// latest (Bookcase.byRecentActivity). Nil: never, or an import they haven't touched.
    var lastActiveAt: String? = nil

    /// The cover to show for this copy: the reader's pick, else the book's.
    var coverUrl: String? { ownCoverUrl ?? book.coverUrl }

    struct Book: Codable, Hashable {
        let id: UUID
        let title: String
        let authors: [String]
        let coverUrl: String?
        let isbn13: String?
        var subtitle: String?
        /// Series from the catalog (a Hardcover import).
        var seriesName: String?
        var seriesPosition: Double?
        var seriesCount: Int?
        var hardcoverSeriesId: LooseID?
        /// Set on comics ("issue", "collected", "graphic_novel", "manga"), for the Books / Comics filter.
        var comicKind: String? = nil
        /// The catalog's page count (turns audiobook listening into pages for the daily ring).
        var pageCount: Int? = nil
        /// When this edition came out.
        var publishedYear: Int? = nil
        /// Genre slugs from the catalog, most fitting first.
        var subjects: [String]? = nil
        /// When the catalog was last asked for genres (nil = never).
        var subjectsCheckedAt: String? = nil

        /// A book the catalog was never asked about: "Group by Genre" looks its genre up.
        var needsGenreLookup: Bool { comicKind == nil && subjectsCheckedAt == nil && (subjects ?? []).isEmpty }

        enum CodingKeys: String, CodingKey {
            case id, title, authors
            case coverUrl = "cover_url"
            case isbn13, subtitle
            case seriesName = "series_name"
            case seriesPosition = "series_position"
            case seriesCount = "series_count"
            case hardcoverSeriesId = "hardcover_series_id"
            case comicKind = "comic_kind"
            case pageCount = "page_count"
            case publishedYear = "published_year"
            case subjects
            case subjectsCheckedAt = "subjects_checked_at"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case bookId = "book_id"
        case status, format
        case progressPercent = "progress_percent"
        case totalPages = "total_pages"
        case totalSeconds = "total_seconds"
        case rating, review
        case reviewHasSpoilers = "review_has_spoilers"
        case moods, pace
        case finishedOn = "finished_on"
        case startedOn = "started_on"
        case spoilerShield = "spoiler_shield"
        case updatedAt = "updated_at"
        case book
        case ownCoverUrl = "cover_url"
        case seriesName = "own_series_name"
        case seriesPosition = "own_series_position"
        case genre = "own_genre"
        case lastActiveAt = "last_active_at"
    }
}

/// A row of your library as the database sends it: the shelf entry, and where you put it.
struct PlacedShelfEntry: Decodable {
    let entry: ShelfEntry
    let libraryPosition: Int?
    let readPosition: Int?
    let stackId: UUID?
    let stackPosition: Int?

    private enum CodingKeys: String, CodingKey {
        case libraryPosition = "library_position"
        case readPosition = "read_position"
        case stackId = "stack_id"
        case stackPosition = "stack_position"
    }

    init(from decoder: Decoder) throws {
        entry = try ShelfEntry(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        libraryPosition = try c.decodeIfPresent(Int.self, forKey: .libraryPosition)
        readPosition = try c.decodeIfPresent(Int.self, forKey: .readPosition)
        stackId = try c.decodeIfPresent(UUID.self, forKey: .stackId)
        stackPosition = try c.decodeIfPresent(Int.self, forKey: .stackPosition)
    }
}

/// Where you put your books, read with the library's rows (mirrors withOwnPlacement in
/// src/lib/data.ts). Only placed and stacked books appear: a place of 0 means "not placed".
struct ShelfPlacement: Equatable {
    /// Entry id -> your place for it within its Library section.
    var libraryOrder: [UUID: Int] = [:]
    /// Entry id -> your place for it on the one Read shelf of "Group by Status".
    var readOrder: [UUID: Int] = [:]
    /// Entry id -> the stack it is in.
    var stackOf: [UUID: UUID] = [:]
    /// Entry id -> your place for it inside its stack.
    var stackOrder: [UUID: Int] = [:]

    init() {}

    init(_ rows: [PlacedShelfEntry]) {
        for row in rows {
            let id = row.entry.id
            if let place = row.libraryPosition, place > 0 { libraryOrder[id] = place }
            if let place = row.readPosition, place > 0 { readOrder[id] = place }
            if let stack = row.stackId {
                stackOf[id] = stack
                if let place = row.stackPosition, place > 0 { stackOrder[id] = place }
            }
        }
    }
}

/// A friend's or clubmate's rating and review of a book.
struct FriendReview: Decodable, Identifiable {
    let userId: UUID
    let status: String
    let rating: Int?
    let review: String?
    let reviewHasSpoilers: Bool
    let moods: [String]
    let pace: String?
    let profile: Profile

    struct Profile: Decodable {
        let username: String
        let displayName: String
        var avatarUrl: String?
        enum CodingKeys: String, CodingKey {
            case username
            case displayName = "display_name"
            case avatarUrl = "avatar_url"
        }
    }

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case status, rating, review
        case reviewHasSpoilers = "review_has_spoilers"
        case moods, pace, profile
    }
}

/// The reader's own rating, review, moods and pace for a shelf entry.
struct ReviewInput: Encodable {
    var rating: Int?
    var review: String?
    var review_has_spoilers: Bool
    var moods: [String]
    var pace: String?

    /// Nothing at all: what "Remove rating and review" saves.
    static let cleared = ReviewInput(rating: nil, review: nil, review_has_spoilers: false, moods: [], pace: nil)

    enum CodingKeys: String, CodingKey { case rating, review, review_has_spoilers, moods, pace }

    /// Writes empty fields as null. The synthesized encoder skips nil optionals, so a
    /// cleared rating would otherwise never reach the server.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(rating, forKey: .rating)
        try c.encode(review, forKey: .review)
        try c.encode(review_has_spoilers, forKey: .review_has_spoilers)
        try c.encode(moods, forKey: .moods)
        try c.encode(pace, forKey: .pace)
    }
}

struct ProfileSummary: Decodable {
    let displayName: String
    let username: String
    var avatarUrl: String?
    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case username
        case avatarUrl = "avatar_url"
    }
}

/// Talks to Aurora's Supabase backend as the signed-in reader. Every query runs under
/// the same row-level security as the web app, so the app can't see or change anything
/// the website couldn't.
///
/// Ground rule: only metadata and positions go to the server. Book files stay on the device.
struct AuroraAPI {
    let client: SupabaseClient

    /// A row of your library: the same lists the website's Library reads (src/lib/reads.ts).
    /// The book under it is the catalog's (books, not shown_book), so the catalog's cover and
    /// your own pick stay apart; ShelfEntry.coverUrl chooses.
    private static let shelfColumns = "\(Reads.myShelfColumns), book:books(\(Reads.shelfBookColumns))"

    func currentUserId() async throws -> UUID {
        try await client.auth.session.user.id
    }

    func myProfile() async throws -> ProfileSummary? {
        let userId = try await currentUserId()
        let rows: [ProfileSummary] = try await client
            .from("profiles")
            .select("display_name, username, avatar_url")
            .eq("id", value: userId.uuidString)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// Streaks, totals, goal and estimates from the website's API (bearer token).
    func stats() async throws -> ReadingStats {
        let data = try await webRequest("api/v1/stats", query: [URLQueryItem(name: "tz", value: TimeZone.current.identifier)])
        return try JSONDecoder().decode(ReadingStats.self, from: data)
    }

    /// A month of your reading log, day by day, from the website's API. `asked` is a month
    /// (YYYY-MM) or a day in it (YYYY-MM-DD); nil is this month.
    func history(_ asked: String? = nil) async throws -> ReadingHistory {
        var query = [URLQueryItem(name: "tz", value: TimeZone.current.identifier)]
        if let asked { query.append(URLQueryItem(name: "month", value: asked)) }
        return try JSONDecoder().decode(ReadingHistory.self, from: try await webRequest("api/v1/history", query: query))
    }

    /// Other readers' reviews of a book that RLS lets this reader see (friends and clubmates).
    func friendsReviews(bookId: UUID) async throws -> [FriendReview] {
        let userId = try await currentUserId()
        return try await client
            .from("user_books")
            .select(Reads.bookReviewColumns)
            .eq("book_id", value: bookId.uuidString)
            .neq("user_id", value: userId.uuidString)
            .not("reviewed_at", operator: .is, value: "null")
            .order("reviewed_at", ascending: false)
            .limit(30)
            .execute()
            .value
    }

    func saveReview(shelfEntryId: UUID, _ input: ReviewInput) async throws {
        try await client
            .from("user_books")
            .update(input)
            .eq("id", value: shelfEntryId.uuidString)
            .execute()
    }

    func setStatus(shelfEntryId: UUID, status: String) async throws {
        /// Back to "want to read" also forgets the finish date, as on the web.
        struct Update: Encodable {
            let status: String
            enum CodingKeys: String, CodingKey { case status, finished_on }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(status, forKey: .status)
                if status == "want_to_read" { try c.encodeNil(forKey: .finished_on) }
            }
        }
        try await client
            .from("user_books")
            .update(Update(status: status))
            .eq("id", value: shelfEntryId.uuidString)
            .execute()
    }

    /// Finished just now: logs 100%, so the last stretch counts as reading done today
    /// (a book never logged before counts no reading time; see `dailyActivity` on the web).
    /// Says so with an Undo, wherever it was tapped.
    func finishToday(_ entry: ShelfEntry, via: UsageStats.ProgressVia, note: String? = nil, minutes: Int? = nil) async throws {
        // An entry needs a format, but the book keeps its own, or none: "physical" on an entry
        // never labels the book (progress_events_apply).
        let format = entry.format ?? "physical"
        let point = await shelfUndoPoint(entry.id)
        try await logProgress(shelfEntryId: entry.id, percent: 100, chapter: nil, format: format, source: "manual", note: note, minutes: minutes)
        UsageStats.progressLogged(format: format, mode: .finished, via: via, finished: true)
        await ShelfUndo.shared.moved(entry.id, to: "finished", from: point, api: self)
        // The reader's finish moment: a stamp, confetti or nothing (`entry` is the copy as it was).
        await FinishMoment.shared.bookFinished(entry)
        // A happy moment: the one place the app may ask for an App Store rating.
        await ReviewPrompt.shared.bookFinished()
    }

    /// A book read before it was shelved, finished on `day` (YYYY-MM-DD) or on a date the
    /// reader doesn't remember (nil). Counts toward that year's books, with no reading time.
    func finishEarlier(shelfEntryId: UUID, day: String?) async throws {
        struct Params: Encodable {
            let p_user_book: UUID
            let p_finished_on: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_user_book, forKey: .p_user_book)
                try c.encode(p_finished_on, forKey: .p_finished_on) // explicit null clears the date
            }
            enum CodingKeys: String, CodingKey { case p_user_book, p_finished_on }
        }
        try await client
            .rpc("finish_book_earlier", params: Params(p_user_book: shelfEntryId, p_finished_on: day))
            .execute()
    }

    /// How a book stands right now, asked for before a move: `undoShelfMove` puts it back. Nil when
    /// it can't be had, and then the move goes ahead without an Undo.
    func shelfUndoPoint(_ shelfEntryId: UUID) async -> AnyJSON? {
        struct Params: Encodable { let p_user_book: UUID }
        let point: AnyJSON? = try? await client
            .rpc("shelf_undo_point", params: Params(p_user_book: shelfEntryId))
            .execute()
            .value
        return point == .null ? nil : point
    }

    /// Takes a move back whole: the place in the book, its dates, stack and spot, and the reading log.
    func undoShelfMove(_ shelfEntryId: UUID, to point: AnyJSON) async throws {
        struct Params: Encodable {
            let p_user_book: UUID
            let p_point: AnyJSON
        }
        try await client
            .rpc("undo_shelf_move", params: Params(p_user_book: shelfEntryId, p_point: point))
            .execute()
    }

    /// Moves several books in one request (or one per `MovedBook.atOnce`), and answers with how each
    /// stood, for `undoMoves`. "finished" is read before, date unknown, as after an import: each
    /// book's page can set the real date.
    func moveBooks(_ shelfEntryIds: [UUID], to status: String) async throws -> [MovedBook] {
        struct Params: Encodable {
            let p_user_books: [UUID]
            let p_status: String
        }
        var moves: [MovedBook] = []
        for ids in shelfEntryIds.chunked(MovedBook.atOnce) {
            let moved: [MovedBook] = try await client
                .rpc("move_books", params: Params(p_user_books: ids, p_status: status))
                .execute()
                .value
            moves += moved
        }
        // Books that are all gone (removed on the website since) moved nowhere.
        if moves.isEmpty, !shelfEntryIds.isEmpty { throw SocialError.message("Something went wrong. Try again.") }
        return moves
    }

    /// Takes a move of several books back: last moved, first back, so each finds the shelf as it left it.
    func undoMoves(_ moves: [MovedBook]) async throws {
        struct Params: Encodable { let p_moves: [MovedBook] }
        for part in moves.chunked(MovedBook.atOnce).reversed() {
            try await client.rpc("undo_move_books", params: Params(p_moves: part)).execute()
        }
    }

    /// The reader's whole shelf, most recently touched first.
    func shelf() async throws -> [ShelfEntry] {
        let userId = try await currentUserId()
        return try await client
            .from("user_books")
            .select(Self.shelfColumns)
            .eq("user_id", value: userId.uuidString)
            .order("updated_at", ascending: false)
            .execute()
            .value
    }

    /// The same shelf with where you put each book (your order in a section and on the Read
    /// shelf, its stack and its place there): one request, as the website's getMyShelf.
    func library() async throws -> (entries: [ShelfEntry], placement: ShelfPlacement) {
        let userId = try await currentUserId()
        let rows: [PlacedShelfEntry] = try await client
            .from("user_books")
            .select(Self.shelfColumns)
            .eq("user_id", value: userId.uuidString)
            .order("updated_at", ascending: false)
            .execute()
            .value
        return (rows.map(\.entry), ShelfPlacement(rows))
    }

    /// Finds or creates the catalog row for a book (de-duplicated by ISBN server-side).
    func upsertBook(title: String, authors: [String], isbn13: String?) async throws -> UUID {
        struct Params: Encodable {
            let p_title: String
            let p_authors: [String]
            let p_isbn13: String?
        }
        return try await client
            .rpc("upsert_book", params: Params(p_title: title, p_authors: authors, p_isbn13: isbn13))
            .execute()
            .value
    }

    /// The reader's shelf entry for a book, creating it (as an in-app ebook read) if needed.
    func ensureShelfEntry(bookId: UUID) async throws -> ShelfEntry {
        let userId = try await currentUserId()
        let existing: [ShelfEntry] = try await client
            .from("user_books")
            .select(Self.shelfColumns)
            .eq("user_id", value: userId.uuidString)
            .eq("book_id", value: bookId.uuidString)
            .limit(1)
            .execute()
            .value
        if let entry = existing.first { return entry }

        struct NewEntry: Encodable {
            let book_id: UUID
            let status: String
            let format: String
            let source: String
        }
        let entry: ShelfEntry = try await client
            .from("user_books")
            .insert(NewEntry(book_id: bookId, status: "reading", format: "ebook", source: "in_app"))
            .select(Self.shelfColumns)
            .single()
            .execute()
            .value
        UsageStats.bookAdded(status: "reading", via: .file, comic: entry.book.comicKind != nil)
        return entry
    }

    /// Appends a progress event. The database moves the shelf position (and so the
    /// reader's spoiler gate) to match.
    func logProgress(shelfEntryId: UUID, percent: Double, chapter: String?, page: Int? = nil, positionSeconds: Int? = nil, format: String = "ebook", source: String = "in_app", note: String? = nil, minutes: Int? = nil, readAlong: Bool = false, measured: ReadingMeasure.Sent? = nil) async throws {
        struct Event: Encodable {
            let user_book_id: UUID
            let format: String
            let percent: Double
            let page: Int?
            let position_seconds: Int?
            let chapter_label: String?
            let source: String
            let note: String?
            /// Time read (the reading timer); left out when nil, so it saves before that column exists.
            let minutes: Int?
            /// The audiobook was playing along; left out when it wasn't, for the same reason.
            let read_along: Bool?
            /// Time and speed for the reader's own pages an hour; left out when there's none.
            let measured: ReadingMeasure.Sent?
        }
        let label = chapter.map { String($0.prefix(200)) }
        try await client
            .from("progress_events")
            .insert(Event(user_book_id: shelfEntryId, format: format, percent: percent, page: page, position_seconds: positionSeconds, chapter_label: label, source: source, note: note.flatMap(Self.logNote), minutes: minutes, read_along: readAlong ? true : nil, measured: measured))
            .execute()
        // No usage signal here: the reader saves its place on its own, and only what the
        // reader logged by hand counts (finishToday, logManualProgress).
    }

    /// A note as the reading log keeps it: trimmed, 1000 characters at most, nil when empty.
    static func logNote(_ typed: String) -> String? {
        let note = String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000))
        return note.isEmpty ? nil : note
    }
}
