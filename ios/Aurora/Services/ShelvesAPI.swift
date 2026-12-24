import Foundation
import Supabase

/// A reader's own named shelf ("Favorites", "Cozy fantasy"). `entryIds` are shelf entry
/// (user_books) ids in the reader's custom order: books they've arranged by position, books
/// added since (position 0) first, newest first. Mirrors loadCollections on the web.
struct ShelfCollection: Decodable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let description: String?
    let entryIds: [UUID]

    private struct Link: Decodable {
        let userBookId: UUID
        let addedAt: String
        let position: Int?
        enum CodingKeys: String, CodingKey {
            case userBookId = "user_book_id"
            case addedAt = "added_at"
            case position
        }
    }

    enum CodingKeys: String, CodingKey { case id, name, description, books }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        let links = (try? c.decode([Link].self, forKey: .books)) ?? []
        entryIds = links.sorted { a, b in
            let pa = a.position ?? 0, pb = b.position ?? 0
            return pa != pb ? pa < pb : a.addedAt > b.addedAt
        }.map(\.userBookId)
    }

    init(id: UUID, name: String, description: String?, entryIds: [UUID]) {
        self.id = id
        self.name = name
        self.description = description
        self.entryIds = entryIds
    }
}

/// One entry in a book's progress history.
struct ProgressEvent: Decodable, Identifiable {
    let id: Int
    let format: String
    let percent: Double
    let page: Int?
    let positionSeconds: Int?
    let chapterLabel: String?
    let note: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id, format, percent, page, note
        case positionSeconds = "position_seconds"
        case chapterLabel = "chapter_label"
        case createdAt = "created_at"
    }

    /// "Page 120", "2h 14m in", or "45%", as on the website's history list.
    var summary: String {
        if let page { return "Page \(page)" }
        if let s = positionSeconds {
            let h = s / 3600, m = (s % 3600) / 60
            return h > 0 ? "\(h)h \(m)m in" : "\(m)m in"
        }
        return "\(Int(percent.rounded(.down)))%"
    }
}

/// A friend's shelf entry, as it shows on their bookcase.
struct FriendShelfEntry: Decodable, BookcaseItem {
    let id: UUID
    let status: String
    let progressPercent: Double
    let rating: Int?
    /// Nil too when they hide when they read each book (profile_shelf() blanks it).
    var finishedOn: String?
    let updatedAt: String
    let book: BookSummary
    /// Their own cover art for this copy, shown off on their bookcase.
    let ownCoverUrl: String?
    /// Their series fix for this copy, so sorting their bookcase by series matches theirs.
    var seriesName: String?
    var seriesPosition: Double?
    /// The series it's named after (SeriesShelf.titleSeries), worked out for the whole bookcase
    /// after it loads; not stored.
    var titleSeries: TitleSeries? = nil
    /// Their own genre for this copy (a slug of Genres); nil = the book's.
    var genre: String? = nil
    /// The stack of theirs this book is in, and its place in it (0 or nil = unplaced).
    var stackId: UUID?
    var stackPosition: Int?
    /// Their copy's length, for its spine in the Spines view.
    var totalPages: Int? = nil

    enum CodingKeys: String, CodingKey {
        case id, status, rating, book
        case totalPages = "total_pages"
        case progressPercent = "progress_percent"
        case finishedOn = "finished_on"
        case updatedAt = "updated_at"
        case ownCoverUrl = "cover_url"
        case seriesName = "own_series_name"
        case seriesPosition = "own_series_position"
        case genre = "own_genre"
        case stackId = "stack_id"
        case stackPosition = "stack_position"
    }

    var bookcaseTitle: String { book.title }
    var bookcaseAuthors: [String] { book.authors }
    var bookcaseCoverURL: URL? { ownCoverUrl.flatMap(URL.init(string:)) ?? book.coverURL }
    var bookcaseCoverAddress: String? { ownCoverUrl ?? book.coverUrl }
    var bookcasePages: Int? { totalPages ?? book.pageCount }
    var bookcaseBookId: UUID { book.id }
    var bookcaseIsComic: Bool { book.comicKind != nil }
    var bookcaseGenre: String? { Genres.of(own: genre, subjects: book.subjects, isComic: book.comicKind != nil) }
    var bookcaseSeries: SeriesSource {
        SeriesSource(ownName: seriesName, ownPosition: seriesPosition, named: titleSeries, title: book.title, subtitle: book.subtitle,
                     catalogName: book.seriesName, catalogPosition: book.seriesPosition, catalogCount: book.seriesCount)
    }
}

/// Opens a book from anywhere: your own book page if it's on your shelf, else a preview
/// with friends' reviews and a way to add it.
struct BookRoute: Hashable, Codable {
    let bookId: UUID
}

extension AuroraAPI {
    private static let collectionColumns = "id, name, description, books:collection_books(user_book_id, added_at, position)"

    /// Someone's custom shelves. RLS returns none when their shelf is hidden from the reader.
    func collections(userId: UUID) async throws -> [ShelfCollection] {
        try await client
            .from("collections")
            .select(Self.collectionColumns)
            .eq("user_id", value: userId.uuidString)
            .order("position")
            .order("created_at")
            .execute()
            .value
    }

    func myCollections() async throws -> [ShelfCollection] {
        try await collections(userId: try await currentUserId())
    }

    /// Makes a shelf, optionally putting a book straight on it.
    @discardableResult
    func createCollection(name: String, entryId: UUID? = nil) async throws -> UUID {
        struct Row: Encodable { let name: String }
        struct Created: Decodable { let id: UUID }
        let created: Created = try await client
            .from("collections")
            .insert(Row(name: name))
            .select("id")
            .single()
            .execute()
            .value
        if let entryId { try await setOnCollection(created.id, entryId: entryId, on: true) }
        return created.id
    }

    func updateCollection(_ id: UUID, name: String, description: String?) async throws {
        struct Update: Encodable {
            let name: String
            let description: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(name, forKey: .name)
                try c.encode(description, forKey: .description) // explicit null clears it
            }
            enum CodingKeys: String, CodingKey { case name, description }
        }
        try await client
            .from("collections")
            .update(Update(name: name, description: description), returning: .minimal)
            .eq("id", value: id.uuidString)
            .execute()
    }

    /// Your own tags by copy ({ copy id: [tags] } from rpc my_book_tags, one answer however
    /// many there are). Separate from the shelf query so the shelf loads before the table is deployed.
    func myBookTags() async throws -> BookTags.Index {
        let raw: [String: [String]] = try await client.rpc("my_book_tags").execute().value
        return BookTags.Index(raw: raw)
    }

    /// Puts one of your tags on your copy. The database checks the rules again.
    func addBookTag(entryId: UUID, tag: String) async throws {
        struct Row: Encodable { let user_book_id: UUID; let tag: String }
        try await client.from("book_tags").insert(Row(user_book_id: entryId, tag: tag), returning: .minimal).execute()
    }

    func removeBookTag(entryId: UUID, tag: String) async throws {
        try await client.from("book_tags").delete()
            .eq("user_book_id", value: entryId.uuidString)
            .eq("tag", value: tag)
            .execute()
    }

    /// Saves the order of the books on a shelf (drag to reorder, "My order").
    func reorderCollectionBooks(_ collectionId: UUID, entryIds: [UUID]) async throws {
        struct Params: Encodable { let p_collection: UUID; let p_entries: [UUID] }
        try await client.rpc("reorder_collection_books", params: Params(p_collection: collectionId, p_entries: entryIds)).execute()
    }

    /// Saves the order of the reader's shelves (the pills on Library and their profile).
    func reorderCollections(_ ids: [UUID]) async throws {
        struct Params: Encodable { let p_ids: [UUID] }
        try await client.rpc("reorder_collections", params: Params(p_ids: ids)).execute()
    }

    /// Your own Library order: entry id -> place within its section, for placed books only
    /// (mirrors withLibraryOrder in src/lib/data.ts). Separate from the shelf query so the
    /// shelf still loads before the column is deployed.
    func libraryOrder() async throws -> [UUID: Int] {
        struct Row: Decodable { let id: UUID; let library_position: Int }
        let userId = try await currentUserId()
        let rows: [Row] = try await client
            .from("user_books")
            .select("id, library_position")
            .eq("user_id", value: userId.uuidString)
            .gt("library_position", value: 0)
            .execute()
            .value
        return Dictionary(rows.map { ($0.id, $0.library_position) }, uniquingKeysWith: { a, _ in a })
    }

    /// Your own order of the one Read shelf ("Group by Status"): entry id -> place, for placed
    /// books only. Separate from the shelf query so the shelf still loads before the column
    /// is deployed.
    func readOrder() async throws -> [UUID: Int] {
        struct Row: Decodable { let id: UUID; let read_position: Int }
        let userId = try await currentUserId()
        let rows: [Row] = try await client
            .from("user_books")
            .select("id, read_position")
            .eq("user_id", value: userId.uuidString)
            .gt("read_position", value: 0)
            .execute()
            .value
        return Dictionary(rows.map { ($0.id, $0.read_position) }, uniquingKeysWith: { a, _ in a })
    }

    /// Saves your order of the Read shelf (rpc reorder_read_shelf).
    func reorderReadShelf(entryIds: [UUID]) async throws {
        struct Params: Encodable { let p_entries: [UUID] }
        try await client.rpc("reorder_read_shelf", params: Params(p_entries: entryIds)).execute()
    }

    /// Saves your order of the books in one Library section (rpc reorder_library).
    func reorderLibrary(entryIds: [UUID]) async throws {
        struct Params: Encodable { let p_entries: [UUID] }
        try await client.rpc("reorder_library", params: Params(p_entries: entryIds)).execute()
    }

    // MARK: Stacks (books grouped like iPhone folders; mirrors src/app/(app)/shelf/actions.ts)

    /// Your stacks' names by id, which stack each stacked book is in, and your own order
    /// inside each stack (entry id -> place, for placed books only), straight from the
    /// database (at once). Fails before the stacks migration is deployed; callers carry on
    /// without stacks. The names are the saved ones: see automaticStackNames.
    func stacks() async throws -> (names: [UUID: String], stackOf: [UUID: UUID], positions: [UUID: Int]) {
        struct Stack: Decodable { let id: UUID; let name: String }
        let userId = try await currentUserId()
        async let stackRows: [Stack] = try await client.from("book_stacks").select("id, name")
            .eq("user_id", value: userId.uuidString).execute().value
        async let memberRows = try await stackMembers(of: userId)
        let (stacks, members) = try await (stackRows, memberRows)
        let names = Dictionary(stacks.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let stackOf = Dictionary(members.map { ($0.id, $0.stack_id) }, uniquingKeysWith: { a, _ in a })
        var positions: [UUID: Int] = [:]
        for member in members {
            if let place = member.stack_position, place > 0 { positions[member.id] = place }
        }
        return (names, stackOf, positions)
    }

    /// Every stacked book with its stack and its place in it.
    private func stackMembers(of userId: UUID) async throws -> [StackMember] {
        do {
            return try await client.from("user_books").select("id, stack_id, stack_position")
                .eq("user_id", value: userId.uuidString).not("stack_id", operator: .is, value: "null").execute().value
        } catch {
            // Before the stack_position column is deployed: the stacks without your order in them.
            return try await client.from("user_books").select("id, stack_id")
                .eq("user_id", value: userId.uuidString).not("stack_id", operator: .is, value: "null").execute().value
        }
    }

    /// Saves your order of the books inside one stack (rpc reorder_stack).
    func reorderStack(_ stack: UUID, entryIds: [UUID]) async throws {
        struct Params: Encodable {
            let p_stack: UUID
            let p_entries: [UUID]
        }
        try await client.rpc("reorder_stack", params: Params(p_stack: stack, p_entries: entryIds)).execute()
    }

    /// Stacks not renamed by hand are named after their books (series, looked up if missing,
    /// else author) by the website, which also saves the names, so both apps agree. It is the
    /// slow part, so the shelf shows the saved names first and takes these when they arrive.
    func automaticStackNames() async throws -> [UUID: String] {
        struct Answer: Decodable { let names: [String: String] }
        let token = try await client.auth.session.accessToken
        var request = URLRequest(url: AppConfig.webURL.appending(path: "api/v1/stacks"))
        request.timeoutInterval = 15
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        return Dictionary(answer.names.compactMap { key, name in UUID(uuidString: key).map { ($0, name) } }, uniquingKeysWith: { a, _ in a })
    }

    /// Stacks books: into `stack`, or a new stack called `name`. Returns the stack.
    @discardableResult
    func stackBooks(_ entryIds: [UUID], name: String?, into stack: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_entries: [UUID]
            let p_name: String?
            let p_stack: UUID?
        }
        return try await client.rpc("stack_books", params: Params(p_entries: entryIds, p_name: name, p_stack: stack)).execute().value
    }

    /// Takes books out of their stack (a stack left with one book comes apart).
    func unstack(_ entryIds: [UUID]) async throws {
        struct Update: Encodable {
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encodeNil(forKey: .stack_id)
            }
            enum CodingKeys: String, CodingKey { case stack_id }
        }
        try await client.from("user_books").update(Update()).in("id", values: entryIds.map(\.uuidString)).execute()
    }

    /// A name typed here sticks; an empty one names the stack after its books again.
    func renameStack(_ id: UUID, name: String) async throws {
        struct Named: Encodable { let name: String; let auto_name: Bool }
        struct Automatic: Encodable { let auto_name: Bool }
        let query = client.from("book_stacks")
        if name.isEmpty {
            try await query.update(Automatic(auto_name: true)).eq("id", value: id.uuidString).execute()
        } else {
            do {
                try await query.update(Named(name: name, auto_name: false)).eq("id", value: id.uuidString).execute()
            } catch {
                // Before the auto_name column is deployed.
                try await client.from("book_stacks").update(["name": name]).eq("id", value: id.uuidString).execute()
            }
        }
    }

    /// Takes the whole stack apart; its books stay.
    func deleteStack(_ id: UUID) async throws {
        try await client.from("book_stacks").delete().eq("id", value: id.uuidString).execute()
    }

    /// Deletes the shelf only; its books stay on the reader's shelf.
    func deleteCollection(_ id: UUID) async throws {
        try await client.from("collections").delete(returning: .minimal).eq("id", value: id.uuidString).execute()
    }

    func setOnCollection(_ collectionId: UUID, entryId: UUID, on: Bool) async throws {
        if on {
            struct Link: Encodable {
                let collection_id: UUID
                let user_book_id: UUID
            }
            try await client
                .from("collection_books")
                .upsert(Link(collection_id: collectionId, user_book_id: entryId), onConflict: "collection_id,user_book_id", returning: .minimal, ignoreDuplicates: true)
                .execute()
        } else {
            try await client
                .from("collection_books")
                .delete(returning: .minimal)
                .eq("collection_id", value: collectionId.uuidString)
                .eq("user_book_id", value: entryId.uuidString)
                .execute()
        }
    }

    /// A friend's whole shelf as their profile shows it (empty when it isn't shared with the
    /// reader). profile_shelf() blanks the dates when the owner hides them from others.
    func friendShelf(userId: UUID) async throws -> [FriendShelfEntry] {
        let book = "book:books!inner(id, title, authors, cover_url, subtitle, series_name, series_position, series_count, comic_kind, subjects, page_count)"
        let columns = "id, status, progress_percent, rating, finished_on, updated_at, cover_url, own_series_name, own_series_position, total_pages"
        struct Params: Encodable { let p_user: UUID }
        let rows: [FriendShelfEntry]
        do {
            rows = try await client
                .rpc("profile_shelf", params: Params(p_user: userId))
                .select("\(columns), own_genre, stack_id, stack_position, \(book)")
                .order("updated_at", ascending: false)
                .limit(2000)
                .execute()
                .value
        } catch let error as PostgrestError where error.code == "PGRST202" {
            // Before the function is deployed: read the table as before. Any other failure
            // shows no books rather than books with dates their owner may hide.
            rows = try await client
                .from("user_books")
                .select("\(columns), \(book)")
                .eq("user_id", value: userId.uuidString)
                .order("updated_at", ascending: false)
                .limit(2000)
                .execute()
                .value
        }
        return SeriesShelf.withTitleSeries(rows)
    }

    /// How someone arranged the bookcase on their profile (the defaults until they choose,
    /// and when the reader can't see their library).
    func profileBookcase(userId: UUID) async throws -> ProfileBookcase {
        struct Params: Encodable { let p_user: UUID }
        let rows: [ProfileBookcase] = try await client.rpc("profile_bookcase", params: Params(p_user: userId)).execute().value
        return rows.first ?? ProfileBookcase()
    }

    /// The boards and keepsakes your own bookcase stands on: what other people see on your profile.
    func myShelfLook() async throws -> ShelfLook {
        try await profileBookcase(userId: try await currentUserId()).look
    }

    /// Someone's stacks' names by id. RLS returns none when their library is hidden from the reader.
    func stackNames(userId: UUID) async throws -> [UUID: String] {
        struct Row: Decodable { let id: UUID; let name: String }
        let rows: [Row] = try await client.from("book_stacks").select("id, name").eq("user_id", value: userId.uuidString).execute().value
        return Dictionary(rows.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    /// Saves "How others see your bookcase" (your own profile).
    func saveProfileBookcase(_ choice: ProfileBookcase) async throws {
        struct Row: Encodable {
            let user_id: UUID
            let bookcase_arrange: String
            let bookcase_stack_series: Bool
            let bookcase_show_dates: Bool
            let bookcase_pinned: [String]
        }
        let row = Row(user_id: try await currentUserId(), bookcase_arrange: choice.arrange.rawValue, bookcase_stack_series: choice.stackSeries,
                      bookcase_show_dates: choice.showDates, bookcase_pinned: ProfileBookcase.cleanPins(choice.pinned).filter(Bookcase.pinnable))
        try await client.from("user_settings").upsert(row, onConflict: "user_id", returning: .minimal).execute()
    }

    // MARK: Genres

    /// The reader's genre for their copy (the shelf it sits on in "Group by Genre"), or nil
    /// for the book's own. Never changes the book for anyone else.
    func setGenre(shelfEntryId: UUID, genre: String?) async throws {
        struct Update: Encodable {
            let genre: String?
            enum CodingKeys: String, CodingKey { case own_genre }
            // Writes nil as null; the synthesized encoder would leave the key out.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(genre, forKey: .own_genre)
            }
        }
        try await client
            .from("user_books")
            .update(Update(genre: genre), returning: .minimal)
            .eq("id", value: shelfEntryId.uuidString)
            .execute()
    }

    struct GenreFill: Decodable {
        /// Books looked up this time (with or without a genre found).
        let checked: Int
        /// Books of the reader's still never looked up.
        let remaining: Int
    }

    /// Asks the website to look up genres for a few of the reader's books the catalog was
    /// never asked about (POST /api/v1/me/library/genres). Call again while `remaining` is
    /// above 0 and the last call checked some.
    func fillLibraryGenres() async throws -> GenreFill {
        let data = try await webRequest("api/v1/me/library/genres", method: "POST")
        return try JSONDecoder().decode(GenreFill.self, from: data)
    }

    // MARK: Book page

    func progressEvents(shelfEntryId: UUID) async throws -> [ProgressEvent] {
        try await client
            .from("progress_events")
            .select("id, format, percent, page, position_seconds, chapter_label, note, created_at")
            .eq("user_book_id", value: shelfEntryId.uuidString)
            .order("created_at", ascending: false)
            .limit(50)
            .execute()
            .value
    }

    /// Undo a mistaken entry. The shelf falls back to the latest remaining one.
    func deleteProgressEvent(_ id: Int) async throws {
        try await client.from("progress_events").delete(returning: .minimal).eq("id", value: id).execute()
    }

    /// Takes the book off the reader's shelf, with its progress, review and custom shelves.
    func removeFromShelf(_ entryId: UUID) async throws {
        try await client.from("user_books").delete(returning: .minimal).eq("id", value: entryId.uuidString).execute()
    }

    func book(_ id: UUID) async throws -> BookSummary? {
        let rows: [BookSummary] = try await client
            .from("books")
            .select("id, title, authors, cover_url")
            .eq("id", value: id.uuidString)
            .limit(1)
            .execute()
            .value
        return rows.first
    }
}

/// A stacked book: its stack and its place in it (nil before the column is deployed).
private struct StackMember: Decodable {
    let id: UUID
    let stack_id: UUID
    let stack_position: Int?
}

/// Private books: a copy only its owner sees. Friends, clubs, feeds and share pictures leave
/// it out; it still counts in the reader's own numbers.
extension AuroraAPI {
    /// Your copies you keep private. Fails before the private-books migration is live (callers
    /// then treat every copy as shared).
    func privateCopies() async throws -> Set<UUID> {
        struct Row: Decodable { let id: UUID }
        let rows: [Row] = try await client
            .from("user_books")
            .select("id")
            .eq("user_id", value: try await currentUserId().uuidString)
            .eq("private", value: true)
            .execute()
            .value
        return Set(rows.map(\.id))
    }

    func setPrivate(entryId: UUID, on: Bool) async throws {
        struct Flag: Encodable { let `private`: Bool }
        try await client.from("user_books").update(Flag(private: on), returning: .minimal).eq("id", value: entryId.uuidString).execute()
    }

    /// Marks a missed day from the past week as read (YYYY-MM-DD), or takes a fixed one back.
    /// Throws the server's reason (`StreakFix.errorText` words it).
    func fixStreakDay(_ day: String, on: Bool) async throws {
        if on {
            struct Params: Encodable { let p_day: String; let p_tz: String }
            try await client.rpc("fix_streak_day", params: Params(p_day: day, p_tz: TimeZone.current.identifier)).execute()
        } else {
            struct Params: Encodable { let p_day: String }
            try await client.rpc("unfix_streak_day", params: Params(p_day: day)).execute()
        }
    }
}
