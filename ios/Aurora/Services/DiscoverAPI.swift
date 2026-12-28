import Foundation

/// An outside or friends' rating on a suggestion: "4.2★ · 1,203 on Open Library".
struct OutsideRating: Decodable, Hashable {
    let average: Double
    let count: Int
    /// "Open Library", "Google Books" or "Book Worms" (friends who rated it).
    let source: String

    var summary: String {
        let n = Words.formatCount(count)
        return source == "Book Worms"
            ? "\(String(format: "%.1f", average))★ · \(n) friends"
            : "\(String(format: "%.1f", average))★ · \(n) on \(source)"
    }
}

/// A friend or clubmate who loved a suggested book.
struct SuggestionPerson: Decodable, Hashable {
    let username: String
    let displayName: String
    let avatarUrl: String?
    let rating: Int
}

/// One suggestion on Library → Discover. Mirrors `Suggestion` in src/domain/discovery.ts.
struct Suggestion: Decodable, Identifiable, Hashable {
    /// "ol:OL45804W" or "tx:…": what "Not for me" stores.
    let key: String
    /// The catalog book, when Book Worms already has it.
    let bookId: UUID?
    let candidate: BookCandidate
    /// Why it's here: "Maya rated it 4.5★". Empty when the row's title says it all.
    let reason: String
    let people: [SuggestionPerson]
    let rating: OutsideRating?
    let pages: Int?
    let moods: [String]
    /// Genre slugs (src/domain/genres.ts).
    let genres: [String]
    /// "Sam wants to read it · Maya rated it 4★": friends and clubmates on any card.
    let social: String?
    /// Already on the reader's want-to-read list ("Read it together"): offer Start reading.
    let onShelf: Bool
    /// Where the reader has it, on an award's page: "finished".
    let shelf: String?
    /// Part of a list that stays whole (an award's year): nothing to turn down.
    let whole: Bool
    /// Up for an award without winning it: said more quietly than the winners around it.
    let runnerUp: Bool

    var id: String { key }

    /// "Read", for a book past "want to read" on a page that shows your own books too.
    var shelfLabel: String? { onShelf ? nil : shelf.flatMap { Bookcase.statusTitles[$0] } }

    private enum CodingKeys: String, CodingKey {
        case key, bookId, candidate, reason, people, rating, pages, moods, genres, social, onShelf, shelf, whole, runnerUp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        bookId = try c.decodeIfPresent(UUID.self, forKey: .bookId)
        candidate = try c.decode(BookCandidate.self, forKey: .candidate)
        reason = try c.decode(String.self, forKey: .reason)
        people = try c.decodeIfPresent([SuggestionPerson].self, forKey: .people) ?? []
        rating = try c.decodeIfPresent(OutsideRating.self, forKey: .rating)
        pages = try c.decodeIfPresent(Int.self, forKey: .pages)
        moods = try c.decodeIfPresent([String].self, forKey: .moods) ?? []
        genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
        social = try c.decodeIfPresent(String.self, forKey: .social)
        onShelf = try c.decodeIfPresent(Bool.self, forKey: .onShelf) ?? false
        shelf = try c.decodeIfPresent(String.self, forKey: .shelf)
        whole = try c.decodeIfPresent(Bool.self, forKey: .whole) ?? false
        runnerUp = try c.decodeIfPresent(Bool.self, forKey: .runnerUp) ?? false
    }

    /// "320 pages · dark · tense"
    /// Pages, from the suggestion or its book.
    var pageCount: Int? { pages ?? candidate.pageCount }

    /// "4.2★ · 320 pages": the faint line under a card.
    var meta: String? {
        let parts = [rating.map { String(format: "%.1f★", $0.average) }, pageCount.map { "\($0) pages" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var detail: String? {
        let parts = [pages.map { "\($0) pages" }].compactMap { $0 } + moods
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// A row of suggestions: "From your people", "Because you loved Piranesi", ...
struct SuggestionRow: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let note: String?
    let items: [Suggestion]

    /// Two "Because you loved" rows share an id, so the title keeps them apart.
    var rowKey: String { "\(id)|\(title)" }
}

extension [SuggestionRow] {
    /// The suggestion back where it stood in `before` (Undo after "Not for me"), in the rows as
    /// they are now: others may have gone, or come, since.
    func puttingBack(_ item: Suggestion, as before: [SuggestionRow]) -> [SuggestionRow] {
        var rows = self
        for (place, row) in before.enumerated() {
            guard let spot = row.items.firstIndex(where: { $0.key == item.key }) else { continue }
            guard let i = rows.firstIndex(where: { $0.rowKey == row.rowKey }) else {
                // It was the last one in its row.
                rows.insert(SuggestionRow(id: row.id, title: row.title, note: row.note, items: [item]), at: Swift.min(place, rows.count))
                continue
            }
            var items = rows[i].items
            guard !items.contains(where: { $0.key == item.key }) else { continue }
            items.insert(item, at: Swift.min(spot, items.count))
            rows[i] = SuggestionRow(id: row.id, title: row.title, note: rows[i].note, items: items)
        }
        return rows
    }
}

/// "What readers say" on a book page. Any source can be missing.
struct BookRatings: Decodable {
    struct BookWorms: Decodable {
        let ratingsCount: Int
        /// Nil until three readers have rated it.
        let average: Double?
        let readers: Int
        let moods: [String]
        let pace: String?
    }

    struct OpenLibrary: Decodable {
        let average: Double
        let count: Int
        let wantToRead: Int?
        let url: String
    }

    struct Google: Decodable {
        let average: Double
        let count: Int
        let url: String?
    }

    let bookWorms: BookWorms?
    let openLibrary: OpenLibrary?
    let google: Google?

    var isEmpty: Bool { bookWorms == nil && openLibrary == nil && google == nil }
}

/// The book "More like this" starts from: a suggestion, or a book's own page.
struct MoreLikeRef: Hashable, Codable {
    let bookId: UUID?
    let title: String
    let authors: [String]
    let openLibraryId: String?

    init(_ s: Suggestion) {
        bookId = s.bookId
        title = s.candidate.title
        authors = s.candidate.authors
        openLibraryId = s.candidate.openLibraryId
    }

    init(bookId: UUID, title: String, authors: [String]) {
        self.bookId = bookId
        self.title = title
        self.authors = authors
        openLibraryId = nil
    }
}

/// The choices under "Not for me".
enum DismissChoice: Equatable {
    case notInterested, notMyKind, tooLong, notThisAuthor, notNow

    /// discovery_dismissals.reason
    var reason: String? {
        switch self {
        case .notMyKind: return "genre"
        case .tooLong: return "length"
        case .notThisAuthor: return "author"
        case .notInterested, .notNow: return nil
        }
    }

    /// Said after it, next to Undo: what Discover will do. In step with dismissedNote in src/domain/discovery.ts.
    func note(pages: Int?, author: String?) -> String {
        switch self {
        case .notNow: return "Hidden for a month."
        case .notMyKind: return "Fewer books like this from now on."
        case .tooLong: if let pages { return "Under \(pages) pages from now on." }
        case .notThisAuthor: if let author { return "Nothing more by \(author)." }
        case .notInterested: break
        }
        return "It won't be suggested again."
    }
}

/// The fixed genre list, in step with src/domain/genres.ts and app.genre_slugs().
enum Genres {
    static let all: [(slug: String, label: String)] = [
        ("fantasy", "Fantasy"), ("science-fiction", "Science fiction"), ("dystopian", "Dystopian"),
        ("romance", "Romance"), ("mystery", "Mystery"), ("thriller", "Thriller"), ("horror", "Horror"),
        ("historical-fiction", "Historical fiction"), ("literary-fiction", "Literary fiction"),
        ("classics", "Classics"), ("adventure", "Adventure"), ("young-adult", "Young adult"),
        ("children", "Children's"), ("graphic-novels", "Graphic novels"), ("short-stories", "Short stories"),
        ("poetry", "Poetry"), ("humor", "Humor"), ("biography", "Biography"), ("memoir", "Memoir"),
        ("history", "History"), ("true-crime", "True crime"), ("science", "Science"),
        ("psychology", "Psychology"), ("philosophy", "Philosophy"), ("self-help", "Self-help"),
        ("business", "Business"), ("politics", "Politics"), ("religion", "Religion"), ("nature", "Nature"),
        ("travel", "Travel"), ("cooking", "Cooking"), ("plays", "Plays"),
    ]
    /// Shown first in Discover's genre chips, after the reader's own favourites.
    static let popular = ["fantasy", "science-fiction", "mystery", "thriller", "romance", "literary-fiction",
                          "historical-fiction", "horror", "memoir", "history", "science", "young-adult"]

    static func label(_ slug: String) -> String { all.first { $0.slug == slug }?.label ?? slug }

    /// The genre comics shelve under when nothing says otherwise.
    static let comics = "graphic-novels"

    static func known(_ slug: String) -> Bool { all.contains { $0.slug == slug } }

    /// The genre's place in the list, for ordering shelves that tie.
    static func rank(_ slug: String) -> Int { all.firstIndex { $0.slug == slug } ?? all.count }

    /// The one genre a copy shelves under in "Group by Genre": the reader's own pick for
    /// their copy, else the catalog's best fit, else Graphic novels for a comic. Nil = none
    /// known yet. Mirrors genreOf in src/domain/genres.ts.
    static func of(own: String?, subjects: [String]?, isComic: Bool) -> String? {
        if let own, known(own) { return own }
        if let fromCatalog = subjects?.first(where: known) { return fromCatalog }
        return isComic ? comics : nil
    }
}

/// Discover's length chips, as on the website (src/domain/discovery.ts LENGTHS).
enum LengthFilter: String, CaseIterable, Identifiable {
    case short, medium, long
    var id: String { rawValue }
    var label: String {
        switch self {
        case .short: "Short"
        case .medium: "Medium"
        case .long: "Long"
        }
    }
    var note: String {
        switch self {
        case .short: "under 250 pages"
        case .medium: "250 to 450 pages"
        case .long: "450+ pages"
        }
    }
}

/// "Tune your picks": the reader's own answers, private to them (public.reader_tastes).
struct ReaderTaste: Codable, Equatable {
    var genres: [String] = []
    var avoidGenres: [String] = []
    var maxPages: Int?
    var loved: [BookCandidate] = []

    enum CodingKeys: String, CodingKey {
        case genres, avoidGenres = "avoid_genres", maxPages = "max_pages", loved
    }
}

/// A club taking nominations now, for "Suggest to a club".
struct OpenRound: Decodable, Identifiable, Hashable {
    let id: UUID
    let clubId: UUID
    let title: String
    let clubName: String

    private enum CodingKeys: String, CodingKey { case id, clubId = "club_id", title, club }
    private struct Club: Decodable { let name: String }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        clubId = try c.decode(UUID.self, forKey: .clubId)
        title = try c.decode(String.self, forKey: .title)
        clubName = try c.decode(Club.self, forKey: .club).name
    }
}

/// Discover: suggestions from friends, clubs, Open Library, and outside ratings. The website
/// builds the rows (src/lib/discovery.ts) so both apps suggest the same books.
extension AuroraAPI {
    /// The reader's suggestion rows. `quick` is the fast subset Home uses; `genre` and
    /// `length` narrow every row.
    func discover(quick: Bool = false, genre: String? = nil, length: LengthFilter? = nil) async throws -> [SuggestionRow] {
        struct Response: Decodable { let rows: [SuggestionRow] }
        var query: [URLQueryItem] = []
        if quick { query.append(URLQueryItem(name: "quick", value: "1")) }
        if let genre { query.append(URLQueryItem(name: "genre", value: genre)) }
        if let length { query.append(URLQueryItem(name: "length", value: length.rawValue)) }
        let data = try await webRequest("api/v1/discover", query: query)
        return try JSONDecoder().decode(Response.self, from: data).rows
    }

    /// "More like this": the same author, then the same genre.
    func moreLike(_ ref: MoreLikeRef) async throws -> [SuggestionRow] {
        struct Response: Decodable { let rows: [SuggestionRow] }
        var query = [URLQueryItem(name: "title", value: ref.title)]
        if let id = ref.bookId { query.append(URLQueryItem(name: "book", value: id.uuidString.lowercased())) }
        if let ol = ref.openLibraryId { query.append(URLQueryItem(name: "ol", value: ol)) }
        query += ref.authors.prefix(3).map { URLQueryItem(name: "author", value: $0) }
        let data = try await webRequest("api/v1/discover/more", query: query)
        return try JSONDecoder().decode(Response.self, from: data).rows
    }

    /// The reader's "Tune your picks" answers, or empty ones.
    func taste() async throws -> ReaderTaste {
        let userId = try await currentUserId()
        let rows: [ReaderTaste] = try await client.from("reader_tastes")
            .select("genres, avoid_genres, max_pages, loved")
            .eq("user_id", value: userId.uuidString)
            .limit(1)
            .execute()
            .value
        return rows.first ?? ReaderTaste()
    }

    func saveTaste(_ taste: ReaderTaste) async throws {
        try await client.from("reader_tastes")
            .upsert(taste, onConflict: "user_id", returning: .minimal)
            .execute()
    }

    /// The reader's clubs that are taking nominations now.
    func openRounds() async throws -> [OpenRound] {
        try await client.from("book_rounds")
            .select(Reads.openRoundColumns)
            .eq("status", value: "nominating")
            .order("created_at", ascending: false)
            .limit(20)
            .execute()
            .value
    }

    /// "I've read it": logs it as read a while ago (no date, no reading time), with an optional rating.
    func alreadyRead(_ s: Suggestion, rating: Int?) async throws {
        try await shelveAsRead(bookId: try await bookId(for: s), finishedOn: nil, rating: rating, via: .discover)
    }

    /// "Start reading" for a book already on the reader's want-to-read list.
    func startReading(_ s: Suggestion) async throws {
        let id = try await bookId(for: s)
        try await shelve(bookId: id, status: "want_to_read", via: .discover, countedAs: "reading")
        struct Row: Decodable { let id: UUID }
        let userId = try await currentUserId()
        let row: Row = try await client.from("user_books").select("id")
            .eq("user_id", value: userId.uuidString)
            .eq("book_id", value: id.uuidString)
            .single()
            .execute()
            .value
        try await setStatus(shelfEntryId: row.id, status: "reading")
    }

    /// Book Worms, Open Library and Google Books ratings for one book.
    func bookRatings(bookId: UUID) async throws -> BookRatings {
        let data = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/ratings")
        return try JSONDecoder().decode(BookRatings.self, from: data)
    }

    /// Undo after "Not for me": the suggestion may come back, and teaches Discover nothing.
    func undoDismissSuggestion(_ s: Suggestion) async throws {
        try await client.from("discovery_dismissals").delete().eq("item_key", value: s.key).execute()
    }

    /// "Not for me". Not interested (`later` false): it never comes back, and two from one
    /// author mute them. Not now (`later` true): hidden for a month.
    /// "Not for me". A reason teaches Discover more (same as the website's
    /// dismissSuggestionAction): "Not my kind of book" counts against the book's genres,
    /// "Too long" sets a length limit, "Not this author" mutes the author straight away.
    func dismissSuggestion(_ s: Suggestion, as choice: DismissChoice = .notInterested) async throws {
        struct Row: Encodable {
            let item_key: String
            let title: String
            let authors: [String]
            let until: String?
            let reason: String?
            let genres: [String]
            let pages: Int?
            enum CodingKeys: String, CodingKey { case item_key, title, authors, until, reason, genres, pages }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(item_key, forKey: .item_key)
                try c.encode(title, forKey: .title)
                try c.encode(authors, forKey: .authors)
                if let until { try c.encode(until, forKey: .until) } else { try c.encodeNil(forKey: .until) }
                if let reason { try c.encode(reason, forKey: .reason) } else { try c.encodeNil(forKey: .reason) }
                try c.encode(genres, forKey: .genres)
                if let pages { try c.encode(pages, forKey: .pages) } else { try c.encodeNil(forKey: .pages) }
            }
        }
        let until = choice == .notNow
            ? Timestamp.string(Date().addingTimeInterval(30 * 86_400)) : nil
        let known = Set(Genres.all.map { $0.slug })
        let row = Row(
            item_key: s.key,
            title: s.candidate.title,
            authors: s.candidate.authors,
            until: until,
            reason: choice.reason,
            genres: Array(s.genres.filter { known.contains($0) }.prefix(6)),
            pages: choice == .tooLong ? s.pageCount : nil
        )
        try await client.from("discovery_dismissals")
            .upsert(row, onConflict: "user_id,item_key", returning: .minimal)
            .execute()
    }

    /// The catalog id for a suggestion, adding it to the catalog first if it's new.
    func bookId(for s: Suggestion) async throws -> UUID {
        if let id = s.bookId { return id }
        return try await upsertBook(s.candidate)
    }

    /// "Want to read": puts the suggestion on the reader's shelf.
    func wantToRead(_ s: Suggestion) async throws {
        let id = try await bookId(for: s)
        try await shelve(bookId: id, status: "want_to_read", pages: s.candidate.pageCount ?? s.pages, via: .discover)
    }
}
