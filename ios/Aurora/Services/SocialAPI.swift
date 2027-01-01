import Foundation
import Supabase

// Friends, people, clubs, discussion, meetings, votes and polls: the website's social
// features (src/lib/data.ts and the server actions next to each page), as the signed-in
// reader. Row-level security decides what each query returns, exactly as on the web.

// MARK: - Models

/// Someone as shown in a list: name, handle and photo.
struct Person: Decodable, Identifiable, Hashable {
    let id: UUID
    let username: String
    let displayName: String
    let avatarUrl: String?

    enum CodingKeys: String, CodingKey {
        case id, username
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
    }
}

/// A person with the friendship row that links them to the reader.
struct FriendLink: Identifiable, Hashable {
    let person: Person
    let friendshipId: UUID
    var id: UUID { person.id }
}

struct FriendsOverview {
    var friends: [FriendLink] = []
    var incoming: [FriendLink] = []
    var outgoing: [FriendLink] = []
    var blocked: [Person] = []

    /// Everyone with a friendship row either way, so search doesn't offer "Add" twice.
    var knownIds: Set<UUID> { Set((friends + incoming + outgoing).map(\.person.id)) }
}

/// A friend's progress event, for "What friends are reading".
struct FriendActivity: Decodable, Identifiable {
    let id: Int
    let percent: Double
    let createdAt: String
    let user: Person?
    var book: BookSummary?
    var cheers: [CheerRow]
    /// Points read that day, set when the feed is collapsed (FriendFeed).
    var gain: Double? = nil

    var feedEvent: FriendFeed.Event {
        FriendFeed.Event(percent: percent, createdAt: createdAt, userId: user?.id, bookId: book?.id)
    }

    enum CodingKeys: String, CodingKey {
        case id, percent, user, book, cheers
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        percent = try c.decode(Double.self, forKey: .percent)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        user = try c.decodeIfPresent(Person.self, forKey: .user)
        book = try c.decodeIfPresent(BookSummary.self, forKey: .book)
        cheers = try c.decodeIfPresent([CheerRow].self, forKey: .cheers) ?? []
    }
}

/// One-tap reactions on a friend's progress. Mirrors src/domain/social.ts.
enum Cheer: String, CaseIterable, Codable, Identifiable {
    case clap, fire, party
    var id: String { rawValue }
    var emoji: String {
        switch self {
        case .clap: "👏"
        case .fire: "🔥"
        case .party: "🎉"
        }
    }
    var label: String {
        switch self {
        case .clap: "Applause"
        case .fire: "On fire"
        case .party: "Celebrate"
        }
    }
}

struct CheerRow: Decodable, Hashable {
    let emoji: String
    let fromUser: UUID
    enum CodingKeys: String, CodingKey {
        case emoji
        case fromUser = "from_user"
    }
}

struct CheerCount: Identifiable {
    let cheer: Cheer
    let count: Int
    let mine: Bool
    var id: Cheer { cheer }

    static func tally(_ rows: [CheerRow], viewer: UUID?) -> [CheerCount] {
        Cheer.allCases.map { cheer in
            let these = rows.filter { $0.emoji == cheer.rawValue }
            return CheerCount(cheer: cheer, count: these.count, mine: viewer != nil && these.contains { $0.fromUser == viewer })
        }
    }
}

/// Someone reading right now: a book open in the app, or a progress log in the last few
/// minutes (the widget's +, an Audible screenshot share, the log sheet).
struct ReadingNow: Decodable, Identifiable {
    let startedAt: String
    let updatedAt: String
    /// "reader" (the in-app reader's heartbeat) or "log" (a progress log; updatedAt = when).
    var via: String = "reader"
    let user: Person
    var book: BookSummary
    var id: UUID { user.id }

    enum CodingKeys: String, CodingKey {
        case user, book, via
        case startedAt = "started_at"
        case updatedAt = "updated_at"
    }

    init(startedAt: String, updatedAt: String, via: String = "reader", user: Person, book: BookSummary) {
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.via = via
        self.user = user
        self.book = book
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startedAt = try c.decode(String.self, forKey: .startedAt)
        updatedAt = try c.decode(String.self, forKey: .updatedAt)
        via = try c.decodeIfPresent(String.self, forKey: .via) ?? "reader"
        user = try c.decode(Person.self, forKey: .user)
        book = try c.decode(BookSummary.self, forKey: .book)
    }

    /// A heartbeat comes every two minutes while the reader is open; five minutes of
    /// silence means they put the book down. A log counts for fifteen minutes (set by the
    /// database). Mirrors src/domain/social.ts.
    static let freshSeconds: TimeInterval = 5 * 60
    static let logFreshSeconds: TimeInterval = 15 * 60
    static let heartbeatSeconds: TimeInterval = 120

    var isLog: Bool { via == "log" }

    /// When it came from a log, the time of that log.
    var loggedAt: String? { isLog ? updatedAt : nil }

    var isFresh: Bool { Self.isFresh(updatedAt: updatedAt, via: via) }

    static func isFresh(updatedAt: String, via: String, now: Date = Date()) -> Bool {
        guard let date = Timestamp.date(updatedAt) else { return false }
        let age = now.timeIntervalSince(date)
        return age >= -60 && age <= (via == "log" ? logFreshSeconds : freshSeconds)
    }

    /// "for 12 min" from the reader, "logged 4m ago" from a log.
    var caption: String { Self.caption(startedAt: startedAt, updatedAt: updatedAt, via: via) }

    static func caption(startedAt: String, updatedAt: String, via: String, now: Date = Date()) -> String {
        if via == "log" { return loggedAgo(updatedAt, now: now) }
        guard let date = Timestamp.date(startedAt) else { return "" }
        let minutes = max(0, Int((now.timeIntervalSince(date) / 60).rounded()))
        if minutes < 1 { return "just started" }
        if minutes < 60 { return "for \(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "for \(h) h" : "for \(h) h \(m) min"
    }

    /// "logged just now", "logged 4m ago".
    static func loggedAgo(_ at: String, now: Date = Date()) -> String {
        guard let date = Timestamp.date(at) else { return "" }
        let minutes = max(0, Int((now.timeIntervalSince(date) / 60).rounded(.down)))
        return minutes < 1 ? "logged just now" : "logged \(minutes)m ago"
    }
}

/// A cheer someone gave the reader's progress.
struct CheerReceived: Decodable, Identifiable {
    let id: UUID
    let emoji: String
    let createdAt: String
    let from: Person?
    var event: Event?
    /// Set instead of event when the cheer is on one of your achievements.
    let achievement: Achievement?
    /// Set instead of event when the cheer is on a book you finished, rated or reviewed.
    var copy: Copy?
    /// Set instead of event when the cheer is on a shelf you shared.
    var shelf: Shelf?

    struct Shelf: Decodable {
        let id: UUID
        let name: String
    }

    struct Copy: Decodable {
        let id: UUID
        let rating: Int?
        let review: String?
        var book: BookSummary?
    }

    struct Achievement: Decodable {
        let id: Int
        let key: String
        let level: Int
    }

    struct Event: Decodable {
        let id: Int
        let percent: Double
        var book: BookSummary?
    }

    enum CodingKeys: String, CodingKey {
        case id, emoji, from, event, achievement, copy, shelf
        case createdAt = "created_at"
    }

    var cheer: Cheer? { Cheer(rawValue: emoji) }
}

/// A book as embedded in club rows, nominations and activity. Its cover is already the one
/// to show, because the database picks it (the rule is in src/lib/shown-book.ts): a query
/// under a reader's or a club's row embeds `book:shown_book(...)` where it would have written
/// `book:books(...)`, and a book on its own selects `cover_url:shown_cover`. Nothing in the
/// app swaps covers afterwards; src/lib/shown-book.test.ts fails on a query that reads the
/// catalog's cover directly.
struct BookSummary: Decodable, Hashable, Identifiable {
    let id: UUID
    let title: String
    let authors: [String]
    let coverUrl: String?
    /// Only loaded where a bookcase can be sorted by series (a friend's shelf).
    var subtitle: String? = nil
    var seriesName: String? = nil
    var seriesPosition: Double? = nil
    var seriesCount: Int? = nil
    /// Only loaded on a friend's shelf: set on comics, for the Books / Comics filter.
    var comicKind: String? = nil
    /// Only loaded on a friend's shelf: genre slugs from the catalog, most fitting first.
    var subjects: [String]? = nil
    /// Only loaded on a friend's shelf: the catalog's page count, for the Spines view.
    var pageCount: Int? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, authors, subtitle, subjects
        case pageCount = "page_count"
        case coverUrl = "cover_url"
        case seriesName = "series_name"
        case seriesPosition = "series_position"
        case seriesCount = "series_count"
        case comicKind = "comic_kind"
    }

    var coverURL: URL? { coverUrl.flatMap { URL(string: $0) } }
}

/// A person's profile page.
struct PersonPage {
    struct Detail: Decodable {
        let id: UUID
        let username: String
        let displayName: String
        let avatarUrl: String?
        let bio: String?
        let favoriteGenres: [String]

        enum CodingKeys: String, CodingKey {
            case id, username, bio
            case displayName = "display_name"
            case avatarUrl = "avatar_url"
            case favoriteGenres = "favorite_genres"
        }

        var summary: Person { Person(id: id, username: username, displayName: displayName, avatarUrl: avatarUrl) }
    }

    struct Friendship {
        let id: UUID
        let status: String
        /// True when they asked the reader.
        let incoming: Bool
    }

    let person: Detail
    let isMe: Bool
    let canSeeShelf: Bool
    let acceptsFriendRequests: Bool
    let friendship: Friendship?
    let sharedClubs: [ClubRef]
    /// Their whole shelf (empty when it isn't shared with the reader).
    let shelf: [FriendShelfEntry]
    /// Their custom shelves, visible to the same people as the shelf.
    let collections: [ShelfCollection]
    /// This year's goal (in books, pages or hours) and how far along it is.
    let goal: YearGoalProgress?
    /// Books this year and all time, streak and days read this week; nil when their privacy hides it.
    let summary: ReaderSummary?
    /// The reader portrait's numbers (reader_portrait()); nil when their privacy hides it, or before the migration.
    var portrait: ReaderPortrait?
    /// Their bookplate, when they made one.
    var bookplate: Bookplate?
    /// How the owner arranged the bookcase on their profile (the defaults until they choose).
    var bookcase = ProfileBookcase()
    /// Their stacks' names by id (empty when their library isn't shared with the reader).
    var stacks: [UUID: String] = [:]
}

/// public.reader_summary(): the "Reading" panel on a profile.
struct ReaderSummary: Decodable, Equatable {
    let booksThisYear: Int
    let booksAllTime: Int
    let streak: Int
    let daysThisWeek: Int

    enum CodingKeys: String, CodingKey {
        case booksThisYear = "books_this_year"
        case booksAllTime = "books_all_time"
        case streak
        case daysThisWeek = "days_this_week"
    }
}

struct ClubRef: Decodable, Identifiable, Hashable {
    let id: UUID
    let name: String
}

enum ClubRole: String, Decodable {
    case owner, admin, member
    var isAdmin: Bool { self != .member }
}

struct ClubSummary: Identifiable, Hashable {
    let id: UUID
    let name: String
    let description: String?
    let role: ClubRole
    let memberCount: Int
    /// The club's emblem and motto, when it has them.
    var look: ClubLook = .empty
}

/// One club on the Clubs list: the current read, your place and the club's, the next meeting,
/// new comments and any open vote. From the club_cards() database function.
struct ClubCard: Decodable, Hashable {
    let clubId: UUID
    let clubBookId: UUID?
    let bookId: UUID?
    let bookTitle: String?
    let bookAuthors: [String]?
    let coverUrl: String?
    /// Nil when the current read isn't in your library yet.
    let myPercent: Double?
    /// Across members whose reading you can see, you included. Nil when nobody has started.
    let averagePercent: Double?
    let readers: Int
    let newComments: Int
    let meetingId: UUID?
    let meetingTitle: String?
    let meetingStartsAt: String?
    let roundId: UUID?
    let roundStatus: String?
    let nominations: Int

    enum CodingKeys: String, CodingKey {
        case readers, nominations
        case clubId = "club_id"
        case clubBookId = "club_book_id"
        case bookId = "book_id"
        case bookTitle = "book_title"
        case bookAuthors = "book_authors"
        case coverUrl = "cover_url"
        case myPercent = "my_percent"
        case averagePercent = "average_percent"
        case newComments = "new_comments"
        case meetingId = "meeting_id"
        case meetingTitle = "meeting_title"
        case meetingStartsAt = "meeting_starts_at"
        case roundId = "round_id"
        case roundStatus = "round_status"
    }

    var coverURL: URL? { coverUrl.flatMap { URL(string: $0) } }
    var meetingStart: Date? { meetingStartsAt.flatMap { Timestamp.date($0) } }
    /// A round that is still taking nominations or votes.
    var openRound: (id: UUID, voting: Bool, nominations: Int)? {
        guard let roundId, let roundStatus, roundStatus != "closed" else { return nil }
        return (roundId, roundStatus == "voting", nominations)
    }
}

/// Words for the club cards. Mirrors src/domain/club-cards.ts.
enum ClubCardCopy {
    static func newComments(_ n: Int) -> String {
        if n <= 0 { return "No new comments" }
        return "\(n) new \(n == 1 ? "comment" : "comments")"
    }

    static func myProgress(_ percent: Double?) -> String {
        guard let percent else { return "You haven't started" }
        if percent >= 100 { return "You finished" }
        return "You \(Percent.whole(percent))%"
    }

    static func clubProgress(average: Double?, readers: Int) -> String? {
        guard let average, readers > 0 else { return nil }
        return "Club average \(Percent.amount(average))%"
    }

    /// "Voting is open: 3 nominations" or "Taking nominations: 2 so far".
    static func roundLine(voting: Bool, nominations n: Int) -> String {
        if voting { return "Voting is open: \(n) \(n == 1 ? "nomination" : "nominations")" }
        return n == 0 ? "Taking nominations for the next book" : "Taking nominations: \(n) so far"
    }

    static func roundAction(voting: Bool) -> String { voting ? "Vote" : "Nominate" }

    /// The club to show on the card of the book you're reading: one that is on it now. With several,
    /// the one that meets first, then the one with the most readers (`clubReading` on the website).
    static func reading(_ bookId: UUID, in cards: some Collection<ClubCard>) -> ClubCard? {
        cards.filter { $0.bookId == bookId && $0.clubBookId != nil }.min { a, b in
            let (first, second) = (a.meetingStart ?? .distantFuture, b.meetingStart ?? .distantFuture)
            if first != second { return first < second }
            if a.readers != b.readers { return a.readers > b.readers }
            return a.clubId.uuidString < b.clubId.uuidString
        }
    }

    /// The line under the club's faces on that card: its next meeting, or the day it wants to be
    /// done by, or just which club it is (`bookCardClubLine` on the website).
    static func bookCardLine(clubName: String, meeting: Date?, finishBy: String?, today: String = DateFormatting.today(), zone: TimeZone = .current) -> String {
        if let meeting { return "Your club meets \(DateFormatting.text(meeting, "EEE, MMM d", zone: zone))" }
        if let finishBy, finishBy >= today, let day = DateFormatting.monthDay(finishBy) { return "Your club finishes by \(day)" }
        return "With \(clubName)"
    }
}

struct ClubMember: Decodable, Identifiable {
    let userId: UUID
    let role: ClubRole
    let joinedAt: String
    let profile: Profile?

    struct Profile: Decodable {
        let username: String
        let displayName: String
        let avatarUrl: String?
        enum CodingKeys: String, CodingKey {
            case username
            case displayName = "display_name"
            case avatarUrl = "avatar_url"
        }
    }

    var id: UUID { userId }
    var name: String { profile?.displayName ?? "Former member" }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case joinedAt = "joined_at"
        case role, profile
    }
}

struct ClubInvite: Decodable, Identifiable {
    let id: UUID
    let code: String
    let role: ClubRole
    let expiresAt: String
    let maxUses: Int?
    let useCount: Int
    /// Made with Share on the club's vote or Up next: it also shows the books.
    let forShare: Bool

    enum CodingKeys: String, CodingKey {
        case id, code, role
        case forShare = "for_share"
        case expiresAt = "expires_at"
        case maxUses = "max_uses"
        case useCount = "use_count"
    }

    /// XXXXX-XXXXX, easier to read aloud (src/domain/invites.ts).
    var formattedCode: String { InviteCode.format(code) }
    var link: URL { InviteCode.link(code) }
}

enum InviteCode {
    /// Accepts codes typed with spaces, dashes or lower case.
    static func normalize(_ input: String) -> String {
        String(input.uppercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }.map(Character.init))
    }

    static func format(_ code: String) -> String {
        let c = normalize(code)
        guard c.count == 10 else { return c }
        return "\(c.prefix(5))-\(c.suffix(5))"
    }

    static func link(_ code: String) -> URL { AppConfig.webURL.appending(path: "join/\(code)") }

    /// The code from a pasted invite link (…/join/CODE) or the code itself.
    static func extract(from input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), let i = url.pathComponents.firstIndex(of: "join"), i + 1 < url.pathComponents.count {
            return normalize(url.pathComponents[i + 1])
        }
        return normalize(trimmed)
    }
}

struct ClubBook: Decodable, Identifiable, Hashable {
    let id: UUID
    let status: String
    let bookId: UUID
    /// When the club made it the current book; nil until then, and where it isn't asked for.
    var startedAt: String?
    let finishBy: String?
    /// When the club read a finished book, as far as anyone remembers.
    var readYear: Int?
    var readMonth: Int?
    /// The one the club picked as its favorite.
    var isFavorite: Bool?
    let book: BookSummary

    var when: ClubPastBooks.When { ClubPastBooks.When(year: readYear, month: readMonth) }

    enum CodingKeys: String, CodingKey {
        case id, status, book
        case bookId = "book_id"
        case startedAt = "started_at"
        case finishBy = "finish_by"
        case readYear = "read_year"
        case readMonth = "read_month"
        case isFavorite = "is_favorite"
    }
}

typealias RsvpResponse = String // "going" | "maybe" | "not_going"

struct Meeting: Decodable, Identifiable, Hashable {
    let id: UUID
    let clubId: UUID
    let clubBookId: UUID?
    let title: String
    let startsAt: String
    let endsAt: String?
    let timezone: String
    let location: String?
    let videoUrl: String?
    let notes: String?
    let rsvps: [Rsvp]
    let clubBook: ClubBookRef?

    struct Rsvp: Decodable, Hashable {
        let userId: UUID
        let response: RsvpResponse
        let profile: Profile?

        struct Profile: Decodable, Hashable {
            var username: String?
            let displayName: String
            var avatarUrl: String?
            enum CodingKeys: String, CodingKey {
                case username
                case displayName = "display_name"
                case avatarUrl = "avatar_url"
            }
        }

        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case response, profile
        }
    }

    struct ClubBookRef: Decodable, Hashable {
        let book: Ref
        struct Ref: Decodable, Hashable {
            let id: UUID
            let title: String
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, title, timezone, location, notes, rsvps
        case clubId = "club_id"
        case clubBookId = "club_book_id"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case videoUrl = "video_url"
        case clubBook = "club_book"
    }

    var start: Date { Timestamp.date(startsAt) ?? .distantPast }
    var end: Date? { endsAt.flatMap(Timestamp.date) }
    func mine(_ userId: UUID?) -> RsvpResponse? { rsvps.first { $0.userId == userId }?.response }

    /// "3 going · 1 maybe", as on the web.
    var rsvpSummary: String {
        let going = rsvps.filter { $0.response == "going" }.count
        let maybe = rsvps.filter { $0.response == "maybe" }.count
        let parts = [going > 0 ? "\(going) going" : nil, maybe > 0 ? "\(maybe) maybe" : nil].compactMap { $0 }
        return parts.isEmpty ? "No RSVPs yet" : parts.joined(separator: " · ")
    }
}

/// Where a clubmate is in the current book.
struct MemberProgress: Decodable, Identifiable {
    let userId: UUID
    let progressPercent: Double
    let status: String
    let format: String?

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case progressPercent = "progress_percent"
        case status, format
    }

    /// "54%", "Finished", mirroring describeProgress on the web.
    var label: String {
        if status == "finished" || progressPercent >= 100 { return "Finished" }
        return Percent.text(progressPercent)
    }
}

struct BookRound: Decodable, Identifiable, Hashable {
    let id: UUID
    let clubId: UUID
    let title: String
    let status: String // nominating | voting | closed
    let nominationsPerMember: Int
    let winnerBookId: UUID?
    let createdAt: String
    let closedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, status
        case clubId = "club_id"
        case nominationsPerMember = "nominations_per_member"
        case winnerBookId = "winner_book_id"
        case createdAt = "created_at"
        case closedAt = "closed_at"
    }
}

/// The book the last vote picked (nil when nobody voted), and how many it was up against.
struct LastPick: Decodable {
    let winnerBookId: UUID?
    let nominations: [Row]

    struct Row: Decodable { let id: UUID }

    enum CodingKeys: String, CodingKey {
        case nominations
        case winnerBookId = "winner_book_id"
    }
}

struct Nomination: Decodable, Identifiable, Hashable {
    let id: UUID
    let bookId: UUID
    let nominatedBy: UUID?
    /// The club's, from the wishlists: nobody's own nomination. `pitch` says how many lists it's on.
    var fromOverlap: Bool?
    let pitch: String?
    let book: BookSummary
    let nominator: Nominator?

    struct Nominator: Decodable, Hashable {
        var username: String?
        let displayName: String
        enum CodingKeys: String, CodingKey { case username, displayName = "display_name" }
    }

    enum CodingKeys: String, CodingKey {
        case id, pitch, book, nominator
        case bookId = "book_id"
        case nominatedBy = "nominated_by"
        case fromOverlap = "from_overlap"
    }
}

struct RoundResult: Decodable {
    let nominationId: UUID
    let bookId: UUID
    let points: Double
    let firstPlace: Int
    let ballots: Int
    /// The worst place a ballot gave it; left off a ballot is last on it.
    let lowestPlace: Int

    enum CodingKeys: String, CodingKey {
        case nominationId = "nomination_id"
        case bookId = "book_id"
        case points
        case firstPlace = "first_place"
        case ballots
        case lowestPlace = "lowest_place"
    }
}

struct RoundDetail {
    let round: BookRound
    let nominations: [Nomination]
    let myBallot: [UUID]?
    let results: [RoundResult]
    /// While voting: how many of the members have. Never who.
    let voted: Int
}

struct Poll: Decodable, Identifiable {
    let id: UUID
    let question: String
    let allowMultiple: Bool
    let closesAt: String?
    let closedAt: String?
    let createdBy: UUID?
    let createdAt: String
    let creator: Creator?
    let options: [Option]
    /// A `var` so a vote can show at once, before the server has answered.
    var votes: [Vote]

    struct Creator: Decodable {
        var username: String?
        let displayName: String
        enum CodingKeys: String, CodingKey { case username, displayName = "display_name" }
    }

    struct Option: Decodable, Identifiable {
        let id: UUID
        let label: String
        let position: Int
    }

    struct Vote: Decodable {
        let optionId: UUID
        let userId: UUID
        enum CodingKeys: String, CodingKey {
            case optionId = "option_id"
            case userId = "user_id"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, question, creator, options, votes
        case allowMultiple = "allow_multiple"
        case closesAt = "closes_at"
        case closedAt = "closed_at"
        case createdBy = "created_by"
        case createdAt = "created_at"
    }

    /// Open until closed by hand or past its closing time (isPollOpen on the web).
    var isOpen: Bool {
        if closedAt != nil { return false }
        if let closesAt, let date = Timestamp.date(closesAt) { return date > Date() }
        return true
    }

    var sortedOptions: [Option] { options.sorted { $0.position < $1.position } }
    func votes(for option: UUID) -> Int { votes.filter { $0.optionId == option }.count }
    func voted(_ option: UUID, by user: UUID?) -> Bool { votes.contains { $0.optionId == option && $0.userId == user } }
    var voterCount: Int { Set(votes.map(\.userId)).count }
}

struct DiscussionComment: Decodable, Identifiable, Hashable {
    let id: UUID
    let parentId: UUID?
    let authorId: UUID?
    let body: String
    let anchorPercent: Double
    let anchorLabel: String?
    let createdAt: String
    let editedAt: String?
    let deletedAt: String?
    let hiddenAt: String?
    let author: Author?
    /// Reactions from readers you can see. Nil where the query doesn't ask for them.
    var reactions: [Reaction]? = nil
    /// The passage it is about, when it's about one.
    var passageId: UUID? = nil
    /// The discussion it's in. Nil where the query doesn't ask for it (a club's reports do).
    var clubBookId: UUID? = nil

    struct Reaction: Decodable, Hashable {
        let kind: String
        let userId: UUID
        enum CodingKeys: String, CodingKey {
            case kind
            case userId = "user_id"
        }
    }

    struct Author: Decodable, Hashable {
        let displayName: String
        let username: String
        let avatarUrl: String?
        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
            case avatarUrl = "avatar_url"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, body, author, reactions
        case clubBookId = "club_book_id"
        case passageId = "passage_id"
        case parentId = "parent_id"
        case authorId = "author_id"
        case anchorPercent = "anchor_percent"
        case anchorLabel = "anchor_label"
        case createdAt = "created_at"
        case editedAt = "edited_at"
        case deletedAt = "deleted_at"
        case hiddenAt = "hidden_at"
    }

    var authorName: String { author?.displayName ?? "Former member" }
}

struct DiscussionSummary: Decodable {
    let visibleCount: Double
    let lockedCount: Double
    let viewerPercent: Double
    let nextLockedPercent: Double?

    enum CodingKeys: String, CodingKey {
        case visibleCount = "visible_count"
        case lockedCount = "locked_count"
        case viewerPercent = "viewer_percent"
        case nextLockedPercent = "next_locked_percent"
    }

    static let empty = DiscussionSummary(visibleCount: 0, lockedCount: 0, viewerPercent: 0, nextLockedPercent: nil)
}

struct Discussion {
    let clubBook: ClubBook
    let clubId: UUID
    var comments: [DiscussionComment]
    /// The spots members marked, with everyone's reactions.
    var passages: [Passage]
    let summary: DiscussionSummary
    /// The reader's own shelf entry for the book, if they've started it.
    let myShelf: MyShelfPosition?
    /// What counts as new this sitting.
    var news: DiscussionNews = .none

    /// Pages in the reader's own copy, else in the book as the club reads it. Nil when nobody knows.
    var totalPages: Int? { myShelf?.totalPages ?? clubBook.book.pageCount }
}

/// What "new" means for this sitting, from visit_discussion().
struct DiscussionNews: Decodable, Equatable {
    /// Comments posted after this are new. Nil on a first visit with nothing to compare to.
    let newSince: String?
    /// Comments anchored past this were unlocked by the reader's progress since last time.
    let unlockedFrom: Double?

    enum CodingKeys: String, CodingKey {
        case newSince = "new_since"
        case unlockedFrom = "unlocked_from"
    }

    static let none = DiscussionNews(newSince: nil, unlockedFrom: nil)
}

struct ReactionTally: Equatable, Identifiable {
    let kind: String
    let count: Int
    let mine: Bool
    var id: String { kind }
}

/// A chapter a writer can tag a comment with.
struct ChapterChoice: Equatable, Hashable {
    let title: String
    /// The comment unlocks once a reader has finished this chapter. Rounded up, never early.
    let anchor: Double
    /// The chapter the writer is in right now.
    let current: Bool
}

struct MyShelfPosition: Decodable {
    let id: UUID
    let status: String
    let progressPercent: Double
    let spoilerShield: Bool
    /// Pages in the reader's own copy.
    let totalPages: Int?

    enum CodingKeys: String, CodingKey {
        case id, status
        case totalPages = "total_pages"
        case progressPercent = "progress_percent"
        case spoilerShield = "spoiler_shield"
    }
}

struct ClubReport: Decodable, Identifiable {
    let id: UUID
    let subjectType: String
    let subjectId: UUID
    let reason: String
    let details: String?
    let status: String
    let createdAt: String
    let reporter: Reporter?

    struct Reporter: Decodable {
        let displayName: String
        enum CodingKeys: String, CodingKey { case displayName = "display_name" }
    }

    enum CodingKeys: String, CodingKey {
        case id, reason, details, status, reporter
        case subjectType = "subject_type"
        case subjectId = "subject_id"
        case createdAt = "created_at"
    }
}

/// A reported message as it was then, for the club's admins (club_message_reports).
struct ReportedMessage: Decodable {
    let reportId: UUID
    let messageId: UUID
    let authorName: String
    let body: String
    let hidden: Bool
    /// Its writer deleted it since.
    let gone: Bool

    enum CodingKeys: String, CodingKey {
        case body, hidden, gone
        case reportId = "report_id"
        case messageId = "message_id"
        case authorName = "author_name"
    }
}

/// What a club's admins look through: the reports, and what was reported.
struct ClubReports {
    var reports: [ClubReport] = []
    /// By the comment's id.
    var comments: [UUID: DiscussionComment] = [:]
    /// By the report's id, while the report is open.
    var messages: [UUID: ReportedMessage] = [:]
}

/// A search result from Open Library / Google Books (src/domain/book-search.ts).
struct BookCandidate: Codable, Hashable, Identifiable {
    let title: String
    let subtitle: String?
    let authors: [String]
    let coverUrl: String?
    let publishedYear: Int?
    let pageCount: Int?
    let isbn13: String?
    let openLibraryId: String?
    let googleBooksId: String?
    /// Set by search when the book is already in Book Worms: your own shelf status.
    var shelf: String? = nil
    /// Set by search: how many people you can see (friends, club members) have it.
    var knownReaders: Int? = nil
    /// Set by search and an author's page: the book's page, when it's already in your library.
    var bookId: UUID? = nil
    /// Set on an author's page: the series it's in, and its number there.
    var seriesName: String? = nil
    var seriesPosition: Double? = nil

    /// The tag a search result shows when it's already in Book Worms (knownLabel in src/domain/book-search.ts).
    var knownLabel: String? {
        if shelf != nil { return "In your Library" }
        guard let n = knownReaders, n > 0 else { return nil }
        return n == 1 ? "1 person you know has this" : "\(n) people you know have this"
    }

    var id: String { [isbn13, openLibraryId, googleBooksId, title + authors.joined()].compactMap { $0 }.first ?? title }
}

/// What adding a book to your own shelf did: added it, moved it from another status (Read to
/// Reading now starts a re-read), or nothing because it was already there.
enum ShelveOutcome: Equatable {
    case added(UUID)
    case moved(UUID, from: String, to: String)
    case alreadyThere(UUID, status: String)

    var bookId: UUID {
        switch self {
        case .added(let id), .moved(let id, _, _), .alreadyThere(let id, _): id
        }
    }

    /// A line for the reader, or nil for a plain add (the book shows up in the library).
    var notice: String? {
        let label = { (s: String) in Bookcase.statusTitles[s] ?? s }
        switch self {
        case .added: return nil
        case .moved(_, let from, let to):
            if from == "finished" && to == "reading" { return "You'd already read this. Moved it to Reading now for a re-read." }
            return "It was in \(label(from)). Moved it to \(label(to))."
        case .alreadyThere(_, let status): return "Already in \(label(status))."
        }
    }
}

/// What a report is about.
enum ReportSubject: String {
    case user, comment, club, meeting, quote, guestbook, message
    /// A recommendation or a note at a spot between friends.
    case friendNote = "friend_note"
    /// An answer under a friend's review.
    case reviewReply = "review_reply"
    /// A shelf somebody shared, and an answer under one.
    case shelf
    case shelfReply = "shelf_reply"
}

enum ReportReason: String, CaseIterable, Identifiable {
    case spoilers, harassment, hate, sexual, spam, piracy, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .spoilers: "Unmarked spoilers"
        case .harassment: "Harassment or bullying"
        case .hate: "Hate speech"
        case .sexual: "Sexual content"
        case .spam: "Spam"
        case .piracy: "Sharing book files or piracy"
        case .other: "Something else"
        }
    }
}

/// Mirrors src/domain/discussion.ts and spoilers.ts.
enum DiscussionCopy {
    /// Why a comment wasn't posted. The database refuses it (42501) only when the writer isn't in
    /// the club anymore, so nothing else asks about that. Mirrors postProblem in discussion.ts.
    static func postProblem(_ error: Error, code: String?) -> String {
        "Couldn't post that. " + (code == "42501" ? "Are you still in this club?" : ErrorText.reason(error, unknown: "Try again."))
    }

    /// "Start", "34%", "The end", or "Ch. 12 · 34%".
    static func anchor(_ percent: Double, label: String?) -> String {
        let pct = percent <= 0 ? "Start" : percent >= 100 ? "The end" : Percent.text(percent)
        if let label, !label.isEmpty { return "\(label) · \(pct)" }
        return pct
    }

    /// The chip on a comment: the chapter it was tagged with when there is one, else the percent.
    static func chip(_ percent: Double, label: String?) -> String {
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? anchor(percent, label: nil) : trimmed
    }

    /// The chapters a writer can tag a comment with: every chapter they have reached, and for a
    /// reply only those from the parent's chapter on. `selected` is where the picker starts: the
    /// writer's own chapter, or the parent's for a reply. Mirrors chapterChoices in discussion.ts.
    static func chapterChoices(_ chapters: [Chapters.Chapter], viewerPercent: Double, floor: Double = 0) -> (choices: [ChapterChoice], selected: Int) {
        let reached = chapters.filter { $0.startPercent <= viewerPercent }
        let currentIndex = reached.last?.index ?? -1
        let minAnchor = min(100, floor.rounded(.up))
        let choices = reached
            .map { ChapterChoice(title: $0.title, anchor: Double(Percent.reach($0.endPercent)), current: $0.index == currentIndex && viewerPercent < 100) }
            .filter { $0.anchor >= minAnchor }
        if choices.isEmpty { return (choices, -1) }
        return (choices, floor > 0 ? 0 : choices.count - 1)
    }

    static func isNew(_ comment: DiscussionComment, news: DiscussionNews, me: UUID?) -> Bool {
        if comment.authorId == me || comment.deletedAt != nil { return false }
        if let since = news.newSince.flatMap({ Timestamp.date($0) }), let created = Timestamp.date(comment.createdAt), created > since { return true }
        if let from = news.unlockedFrom { return comment.anchorPercent > from }
        return false
    }

    /// "4 comments unlocked since you were last here", or nil when your reading unlocked none.
    static func unlocked(_ comments: [DiscussionComment], news: DiscussionNews, me: UUID?) -> String? {
        guard let from = news.unlockedFrom else { return nil }
        let n = comments.filter { $0.authorId != me && $0.deletedAt == nil && $0.anchorPercent > from }.count
        if n == 0 { return nil }
        return "\(n) \(n == 1 ? "comment" : "comments") unlocked since you were last here"
    }

    /// The kinds the database accepts (comment_reactions_kind), in display order.
    static let reactions = ["love", "laugh", "same", "wow"]
    static let reactionLabels = ["love": "Love", "laugh": "Laugh", "same": "Same", "wow": "Wow"]
    static let reactionSymbols = ["love": "heart", "laugh": "face.smiling", "same": "hand.raised", "wow": "sparkles"]

    /// One entry per kind, in display order, with how many readers chose it and whether you did.
    static func tally(_ reactions: [DiscussionComment.Reaction], me: UUID?) -> [ReactionTally] {
        Self.reactions.map { kind in
            let of = reactions.filter { $0.kind == kind }
            return ReactionTally(kind: kind, count: of.count, mine: of.contains { $0.userId == me })
        }
    }

    static func locked(count: Int, next: Double?) -> String? {
        guard count > 0 else { return nil }
        let noun = count == 1 ? "comment" : "comments"
        let where_ = next.map { ", the next at \(Percent.reach($0))%" } ?? ""
        return "\(count) \(noun) further ahead\(where_). Keep reading to unlock."
    }

    // Client-side profanity filter (App Store 1.2), same list as src/domain/moderation.ts.
    static let blocklist = [
        "fuck", "fucks", "fucked", "fucker", "fuckers", "fucking", "fuckin", "motherfucker", "motherfuckers",
        "motherfucking", "shit", "shits", "shitty", "bullshit", "bitch", "bitches", "cunt", "cunts",
        "asshole", "assholes", "arsehole", "arseholes", "bastard", "bastards", "dick", "dicks", "dickhead",
        "dickheads", "cocksucker", "cocksuckers", "twat", "twats", "wanker", "wankers",
        "pussy", "slut", "sluts", "slutty", "whore", "whores", "blowjob", "blowjobs", "handjob", "handjobs",
        "dumbass", "dumbasses", "nigger", "niggers", "nigga", "niggas", "faggot", "faggots", "fag", "fags",
        "dyke", "dykes", "tranny", "trannies", "retard", "retards", "retarded", "kike", "kikes", "spic",
        "spics", "gook", "gooks", "wetback", "wetbacks", "paki", "pakis", "raghead", "ragheads", "towelhead",
        "towelheads", "kys",
    ]
    private static let pattern = try? NSRegularExpression(pattern: "\\b(\(blocklist.joined(separator: "|")))\\b", options: .caseInsensitive)
    /// Words that are also names. Capitalized they are left alone, because in a book app that
    /// is nearly always a title or an author ("Moby-Dick", "Philip K. Dick", "Gentleman Bastard",
    /// "Van Dyke").
    static let alsoNames: Set<String> = ["dick", "bastard", "dyke"]

    static func display(_ text: String, filter: Bool) -> String {
        guard filter, let pattern else { return text }
        let ns = text as NSString
        var result = text
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            let word = ns.substring(with: match.range)
            if alsoNames.contains(word.lowercased()), let first = word.first, first.isUppercase { continue }
            let masked = String(word.prefix(1)) + String(repeating: "•", count: max(0, word.count - 1))
            result = (result as NSString).replacingCharacters(in: match.range, with: masked)
        }
        return result
    }
}

/// Threads of comments: replies nest under their root; a reply whose parent the reader
/// can't see is shown on its own. Mirrors buildThreads in src/domain/discussion.ts.
struct CommentThread: Identifiable {
    let comment: DiscussionComment
    var replies: [DiscussionComment]
    let orphan: Bool
    var id: UUID { comment.id }

    static func build(_ comments: [DiscussionComment]) -> [CommentThread] {
        let byId = Dictionary(comments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func root(of c: DiscussionComment) -> DiscussionComment {
            var current = c
            var seen: Set<UUID> = []
            while let parent = current.parentId, let next = byId[parent], !seen.contains(current.id) {
                seen.insert(current.id)
                current = next
            }
            return current
        }
        var order: [UUID] = []
        var threads: [UUID: CommentThread] = [:]
        for c in comments {
            let r = root(of: c)
            if threads[r.id] == nil {
                threads[r.id] = CommentThread(comment: r, replies: [], orphan: r.parentId != nil)
                order.append(r.id)
            }
            if r.id != c.id { threads[r.id]?.replies.append(c) }
        }
        return order.compactMap { threads[$0] }
            .filter { $0.comment.deletedAt == nil || $0.replies.contains { $0.deletedAt == nil } }
            .map { t in
                var t = t
                t.replies = t.replies.filter { $0.deletedAt == nil }.sorted { $0.createdAt < $1.createdAt }
                return t
            }
            .sorted { a, b in
                a.comment.anchorPercent != b.comment.anchorPercent
                    ? a.comment.anchorPercent < b.comment.anchorPercent
                    : a.comment.createdAt < b.comment.createdAt
            }
    }
}

enum SocialError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let text) = self { return text }
        return nil
    }
}

// MARK: - Queries and actions

extension AuroraAPI {
    /// Open reports waiting for the people who run Book Worms; nil for everyone else.
    func operatorOpenReports() async -> Int? {
        guard let isOperator: Bool = try? await client.rpc("is_operator").execute().value, isOperator else { return nil }
        return (try? await client.rpc("operator_open_report_count").execute().value) ?? 0
    }

    // MARK: Friends

    func friendsOverview() async throws -> FriendsOverview {
        let me = try await currentUserId()
        struct Row: Decodable {
            let id: UUID
            let requesterId: UUID
            let addresseeId: UUID
            let status: String
            let requester: Person?
            let addressee: Person?
            enum CodingKeys: String, CodingKey {
                case id, status, requester, addressee
                case requesterId = "requester_id"
                case addresseeId = "addressee_id"
            }
        }
        async let rowsTask: [Row] = client
            .from("friendships")
            .select(Reads.friendshipColumns)
            .order("created_at", ascending: false)
            .execute()
            .value
        // Profiles RLS hides blocked people even from the blocker, so this goes through an RPC.
        async let blockedTask: [Person] = client.rpc("my_blocks").execute().value
        let rows = try await rowsTask
        var overview = FriendsOverview()
        overview.blocked = (try? await blockedTask) ?? []
        for f in rows {
            guard let other = f.requesterId == me ? f.addressee : f.requester else { continue } // hidden by a block
            let link = FriendLink(person: other, friendshipId: f.id)
            if f.status == "accepted" { overview.friends.append(link) }
            else if f.addresseeId == me { overview.incoming.append(link) }
            else { overview.outgoing.append(link) }
        }
        overview.friends.sort { $0.person.displayName.localizedCaseInsensitiveCompare($1.person.displayName) == .orderedAscending }
        return overview
    }

    /// People by username or name. Blocked people never appear (profiles RLS).
    func searchPeople(_ query: String) async throws -> [Person] {
        let me = try await currentUserId()
        let allowed = CharacterSet.lowercaseLetters.union(.decimalDigits).union(CharacterSet(charactersIn: "_ "))
        let q = String(String(query.lowercased().unicodeScalars.filter { $0.isASCII && allowed.contains($0) }.map(Character.init))
            .trimmingCharacters(in: .whitespaces).prefix(40))
        guard q.count >= 2 else { return [] }
        return try await client
            .from("profiles")
            .select(Reads.person)
            .or("username.ilike.\"\(q.replacingOccurrences(of: " ", with: "_"))%\",display_name.ilike.\"%\(q)%\"")
            .neq("id", value: me.uuidString)
            .not("onboarded_at", operator: .is, value: "null")
            .limit(10)
            .execute()
            .value
    }

    /// People you likely already know and aren't friends with yet (friend_suggestions()). Empty
    /// for most people, and empty when it can't load: the Friends screen shows nothing then.
    func friendSuggestions(limit: Int = 8) async -> [FriendSuggestion] {
        struct Params: Encodable { let p_limit: Int }
        guard let data = try? await client.rpc("friend_suggestions", params: Params(p_limit: limit)).execute().data else { return [] }
        return FriendSuggestion.decodeList(data)
    }

    /// One entry per friend, book and day (see FriendFeed), newest first.
    func friendActivity(friendIds: [UUID], limit: Int = 20) async throws -> [FriendActivity] {
        guard !friendIds.isEmpty else { return [] }
        var rows: [FriendActivity] = try await client
            .from("progress_events")
            .select(Reads.activityColumns)
            .in("user_id", values: friendIds.map(\.uuidString))
            .order("created_at", ascending: false)
            // The reader logs often; read enough raw logs to fill `limit` rows after collapsing.
            .limit(limit * 15)
            .execute()
            .value
        let kept = FriendFeed.collapse(rows.map(\.feedEvent), limit: limit)
        rows = kept.map { k in
            var row = rows[k.index]
            row.gain = k.gain
            return row
        }
        return rows
    }

    // MARK: Reading now and cheers

    /// Who is reading right now (a book open in the app, or a fresh log): friends and clubmates
    /// whose shelf you can see and who left "Show when I'm reading" on (RLS). Pass ids to narrow
    /// it to friends.
    func readingNow(userIds: [UUID]? = nil) async throws -> [ReadingNow] {
        let me = try await currentUserId()
        if let userIds, userIds.isEmpty { return [] }
        let since = Timestamp.string(Date().addingTimeInterval(-ReadingNow.logFreshSeconds))
        var query = client
            .from("reading_presence")
            .select(Reads.readingNowColumns)
            .neq("user_id", value: me.uuidString)
            .gte("updated_at", value: since)
        if let userIds { query = query.in("user_id", values: userIds.map(\.uuidString)) }
        let rows: [ReadingNow] = try await query
            .order("started_at", ascending: false)
            .limit(30)
            .execute()
            .value
        return rows.filter(\.isFresh)
    }

    /// When each of these people was last active (app or website open, a cheer, a comment...),
    /// by id. RLS leaves out anyone whose shelf you can't see or who turned "Show when I'm
    /// reading" off. Mirrors getLastActive in src/lib/data.ts.
    func lastActive(userIds: [UUID]) async throws -> [UUID: String] {
        if userIds.isEmpty { return [:] }
        struct Row: Decodable { let user_id: UUID; let active_at: String }
        let rows: [Row] = try await client
            .from("user_last_active")
            .select("user_id, active_at")
            .in("user_id", values: userIds.map(\.uuidString))
            .execute()
            .value
        return Dictionary(rows.map { ($0.user_id, $0.active_at) }, uniquingKeysWith: { a, b in max(a, b) })
    }

    /// The reader's heartbeat while a book is open; nil when it closes. The server ignores
    /// it when "Show when I'm reading" is off.
    func setReadingNow(bookId: UUID?) async throws {
        struct Params: Encodable { let p_book: UUID? }
        try await client.rpc("set_reading_now", params: Params(p_book: bookId)).execute()
    }

    /// Gives (or takes back) a cheer on someone's progress. RLS decides whose you can cheer.
    func setCheer(_ cheer: Cheer, on eventId: Int, given: Bool) async throws {
        if given {
            struct New: Encodable { let progress_event_id: Int; let emoji: String }
            do {
                try await client.from("cheers").insert(New(progress_event_id: eventId, emoji: cheer.rawValue)).execute()
            } catch let error as PostgrestError where error.code == "23505" {
                // Already cheered (double tap).
            }
        } else {
            let me = try await currentUserId()
            try await client
                .from("cheers")
                .delete()
                .eq("progress_event_id", value: eventId)
                .eq("emoji", value: cheer.rawValue)
                .eq("from_user", value: me.uuidString)
                .execute()
        }
    }

    /// Cheers other people gave the reader's progress in the last two weeks.
    func cheersForMe(days: Int = 14, limit: Int = 12) async throws -> [CheerReceived] {
        let me = try await currentUserId()
        struct Cleared: Decodable {
            let cheersClearedAt: String?
            enum CodingKeys: String, CodingKey { case cheersClearedAt = "cheers_cleared_at" }
        }
        async let cleared: [Cleared] = client
            .from("user_settings")
            .select("cheers_cleared_at")
            .eq("user_id", value: me.uuidString)
            .limit(1)
            .execute()
            .value
        let rows = try await cheersReceived(by: me, days: days, limit: limit)
        // Cheers you cleared (the ✕ on Home, or reading the cheer notification) stay off Home.
        let clearedAt = ((try? await cleared)?.first?.cheersClearedAt).flatMap(Timestamp.date)
        return rows.filter { c in
            guard let clearedAt else { return true }
            return (Timestamp.date(c.createdAt) ?? .distantPast) > clearedAt
        }
    }

    /// Every cheer you received lately, cleared or not: rows in Social's Friend activity, where
    /// Home's cheers line and the cheer notifications lead. Mirrors getCheerHistory().
    func cheerHistory(days: Int = 30, limit: Int = 60) async throws -> [CheerReceived] {
        try await cheersReceived(by: try await currentUserId(), days: days, limit: limit)
    }

    private func cheersReceived(by me: UUID, days: Int, limit: Int) async throws -> [CheerReceived] {
        let since = Timestamp.string(Date().addingTimeInterval(-Double(days) * 86_400))
        // They cheered your reading, so the book shows your own cover art (the log is yours).
        let rows: [CheerReceived] = try await client
            .from("cheers")
            .select(Reads.cheerReceivedColumns)
            .eq("to_user", value: me.uuidString)
            .gte("created_at", value: since)
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
        return rows.filter { $0.from != nil && $0.cheer != nil }
    }

    /// Takes the cheers line off Home (here and on the website) and marks cheer notifications read.
    func clearMyCheers() async throws {
        try await client.rpc("clear_my_cheers").execute()
    }

    /// Sends a request, or accepts theirs if they already asked.
    func addFriend(_ userId: UUID) async throws {
        let me = try await currentUserId()
        struct Status: Encodable { let status = "accepted" }
        struct Id: Decodable { let id: UUID }
        let accepted: [Id] = try await client
            .from("friendships")
            .update(Status())
            .eq("requester_id", value: userId.uuidString)
            .eq("addressee_id", value: me.uuidString)
            .eq("status", value: "pending")
            .select("id")
            .execute()
            .value
        if accepted.isEmpty {
            struct New: Encodable { let addressee_id: UUID }
            try await client.from("friendships").insert(New(addressee_id: userId), returning: .minimal).execute()
            UsageStats.friendRequested()
        }
    }

    func acceptFriend(friendshipId: UUID) async throws {
        struct Status: Encodable { let status = "accepted" }
        try await client.from("friendships").update(Status(), returning: .minimal).eq("id", value: friendshipId.uuidString).execute()
    }

    /// Decline, cancel or unfriend: all delete the row.
    func removeFriendship(_ friendshipId: UUID) async throws {
        try await client.from("friendships").delete(returning: .minimal).eq("id", value: friendshipId.uuidString).execute()
    }

    /// Blocking hides both people from each other everywhere and ends any friendship.
    func block(_ userId: UUID) async throws {
        struct New: Encodable { let blocked_id: UUID }
        try await client.from("blocks").insert(New(blocked_id: userId), returning: .minimal).execute()
    }

    func unblock(_ userId: UUID) async throws {
        try await client.from("blocks").delete(returning: .minimal).eq("blocked_id", value: userId.uuidString).execute()
    }

    func report(_ subject: ReportSubject, id: UUID, reason: ReportReason, details: String?) async throws {
        struct New: Encodable {
            let subject_type: String
            let subject_id: UUID
            let reason: String
            let details: String?
        }
        let text = details?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await client
                .from("reports")
                .insert(New(subject_type: subject.rawValue, subject_id: id, reason: reason.rawValue, details: text?.isEmpty == false ? String(text!.prefix(2000)) : nil), returning: .minimal)
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {
            // One open report per person per thing: a repeat is already in the queue.
        }
    }

    // MARK: People

    func person(username: String) async throws -> PersonPage? {
        let me = try await Perf.time("profile.session") { try await currentUserId() }
        let found: [PersonPage.Detail] = try await Perf.time("profile.person") { try await client
            .from("profiles")
            .select(Reads.personPageColumns)
            .eq("username", value: username.lowercased())
            .limit(1)
            .execute()
            .value }
        guard let person = found.first else { return nil }
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())

        struct FriendshipRow: Decodable {
            let id: UUID
            let status: String
            let requesterId: UUID
            enum CodingKeys: String, CodingKey {
                case id, status
                case requesterId = "requester_id"
            }
        }
        struct ClubRow: Decodable { let club: ClubRef? }
        struct MyClub: Decodable { let clubId: UUID; enum CodingKeys: String, CodingKey { case clubId = "club_id" } }
        struct Access: Decodable {
            let canSeeShelf: Bool
            let acceptsFriendRequests: Bool
            enum CodingKeys: String, CodingKey {
                case canSeeShelf = "can_see_shelf"
                case acceptsFriendRequests = "accepts_friend_requests"
            }
        }
        struct Params: Encodable { let p_user: UUID }

        let pid = person.id.uuidString
        async let friendship: [FriendshipRow] = Perf.time("profile.friendship") { try await client
            .from("friendships")
            .select("id, status, requester_id")
            .or("and(requester_id.eq.\(me.uuidString),addressee_id.eq.\(pid)),and(requester_id.eq.\(pid),addressee_id.eq.\(me.uuidString))")
            .limit(1)
            .execute()
            .value }
        async let theirClubs: [ClubRow] = Perf.time("profile.theirClubs") { try await client.from("club_memberships").select("club:clubs(id, name)").eq("user_id", value: pid).execute().value }
        async let myClubs: [MyClub] = Perf.time("profile.myClubs") { try await client.from("club_memberships").select("club_id").eq("user_id", value: me.uuidString).execute().value }
        async let shelf = Perf.time("profile.shelf") { try await friendShelf(userId: person.id) }
        async let collections = Perf.time("profile.collections") { try await self.collections(userId: person.id) }
        async let bookcase = Perf.time("profile.bookcase") { try await profileBookcase(userId: person.id) }
        async let stacks = Perf.time("profile.stacks") { try await stackNames(userId: person.id) }
        // Nil when they set no goal, or their reading is hidden from this viewer.
        async let goal = Perf.time("profile.goal") { try await readerGoal(userId: person.id, year: year) }
        async let access: [Access] = Perf.time("profile.access") { try await client.rpc("profile_access", params: Params(p_user: person.id)).execute().value }
        struct SummaryParams: Encodable { let p_user: UUID; let p_tz: String }
        // No row when their privacy settings hide their reading from this viewer.
        async let summary: [ReaderSummary] = Perf.time("profile.summary") { try await client
            .rpc("reader_summary", params: SummaryParams(p_user: person.id, p_tz: TimeZone.current.identifier))
            .execute()
            .value }
        // Null under the same rule.
        async let portrait: ReaderPortrait? = Perf.time("profile.portrait") { try await client
            .rpc("reader_portrait", params: SummaryParams(p_user: person.id, p_tz: TimeZone.current.identifier))
            .execute()
            .value }
        async let bookplate = Perf.time("profile.bookplate") { try await self.bookplate(userId: person.id) }

        let mine = Set(((try? await myClubs) ?? []).map(\.clubId))
        let f = (try? await friendship)?.first
        let goalRow = try? await goal
        let isMe = person.id == me
        let acc = (try? await access)?.first
        return PersonPage(
            person: person,
            isMe: isMe,
            canSeeShelf: isMe || (acc?.canSeeShelf ?? (f?.status == "accepted")),
            acceptsFriendRequests: acc?.acceptsFriendRequests ?? true,
            friendship: f.map { .init(id: $0.id, status: $0.status, incoming: $0.requesterId == person.id) },
            sharedClubs: ((try? await theirClubs) ?? []).compactMap(\.club).filter { mine.contains($0.id) },
            shelf: (try? await shelf) ?? [],
            collections: (try? await collections) ?? [],
            goal: goalRow,
            summary: (try? await summary)?.first,
            portrait: try? await portrait,
            bookplate: try? await bookplate,
            bookcase: (try? await bookcase) ?? ProfileBookcase(),
            stacks: (try? await stacks) ?? [:]
        )
    }

    // MARK: Clubs

    func myClubs() async throws -> [ClubSummary] {
        let me = try await currentUserId()
        struct Row: Decodable {
            let role: ClubRole
            let clubs: Club
            struct Club: Decodable {
                let id: UUID
                let name: String
                let description: String?
                let clubMemberships: [Count]
                enum CodingKeys: String, CodingKey {
                    case id, name, description
                    case clubMemberships = "club_memberships"
                }
            }
            struct Count: Decodable { let count: Int }
        }
        // Asked apart, so the list never fails over a club's look.
        async let looks = clubLooks()
        let rows: [Row] = try await client
            .from("club_memberships")
            .select(Reads.myClubColumns)
            .eq("user_id", value: me.uuidString)
            .order("joined_at", ascending: true)
            .execute()
            .value
        let found = await looks
        return rows.map {
            ClubSummary(id: $0.clubs.id, name: $0.clubs.name, description: $0.clubs.description, role: $0.role, memberCount: $0.clubs.clubMemberships.first?.count ?? 0, look: found[$0.clubs.id] ?? .empty)
        }
    }

    /// What each of your clubs is up to, keyed by club. Best effort: the list still shows without it.
    func clubCards() async -> [UUID: ClubCard] {
        let rows: [ClubCard] = (try? await client.rpc("club_cards").execute().value) ?? []
        return Dictionary(rows.map { ($0.clubId, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func createClub(name: String, description: String?) async throws -> UUID {
        struct Params: Encodable {
            let p_name: String
            let p_description: String?
        }
        let desc = description?.trimmingCharacters(in: .whitespacesAndNewlines)
        let id: UUID = try await client
            .rpc("create_club", params: Params(p_name: name.trimmingCharacters(in: .whitespacesAndNewlines), p_description: desc?.isEmpty == false ? desc : nil))
            .execute()
            .value
        UsageStats.clubJoined(.created)
        return id
    }

    struct InvitePreview: Decodable {
        let clubId: UUID
        let clubName: String
        let memberCount: Int
        let role: ClubRole
        /// The club's emblem and motto, so the invite looks like the club.
        let look: ClubLook
        /// What the club is voting on or has up next, for a link made with Share; nil for an ordinary invite.
        let showing: ClubShowing?
        enum CodingKeys: String, CodingKey {
            case clubId = "club_id"
            case clubName = "club_name"
            case memberCount = "member_count"
            case role, showing
        }

        init(clubId: UUID, clubName: String, memberCount: Int, role: ClubRole, look: ClubLook = .empty, showing: ClubShowing? = nil) {
            self.clubId = clubId
            self.clubName = clubName
            self.memberCount = memberCount
            self.role = role
            self.look = look
            self.showing = showing
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            clubId = try c.decode(UUID.self, forKey: .clubId)
            clubName = try c.decode(String.self, forKey: .clubName)
            memberCount = try c.decode(Int.self, forKey: .memberCount)
            role = try c.decode(ClubRole.self, forKey: .role)
            // The emblem and motto ride on the same row; none before they're live.
            look = (try? ClubLook(from: decoder)) ?? .empty
            showing = try? c.decodeIfPresent(ClubShowing.self, forKey: .showing)
        }
    }

    func previewInvite(code: String) async throws -> InvitePreview? {
        struct Params: Encodable { let p_code: String }
        let rows: [InvitePreview] = try await client.rpc("preview_club_invite", params: Params(p_code: code)).execute().value
        return rows.first
    }

    func redeemInvite(code: String) async throws -> UUID {
        struct Params: Encodable { let p_code: String }
        let clubId: UUID = try await client.rpc("redeem_club_invite", params: Params(p_code: code)).execute().value
        UsageStats.clubJoined(.inviteLink)
        return clubId
    }

    struct ClubDetail {
        let id: UUID
        let name: String
        let description: String?
        let myRole: ClubRole
        let members: [ClubMember]
        let invites: [ClubInvite]
        let meetings: [Meeting]
        let books: [ClubBook]
        /// The club's emblem and motto, when it has them.
        var look: ClubLook = .empty

        var current: ClubBook? { books.first { $0.status == "current" } }
        var upNext: [ClubBook] { books.filter { $0.status == "upcoming" } }
        func name(of userId: UUID) -> String { members.first { $0.userId == userId }?.name ?? "Member" }
    }

    func club(_ clubId: UUID) async throws -> ClubDetail? {
        let me = try await currentUserId()
        struct Club: Decodable {
            let id: UUID
            let name: String
            let description: String?
        }
        let cid = clubId.uuidString
        let found: [Club] = try await client.from("clubs").select("id, name, description").eq("id", value: cid).limit(1).execute().value
        guard let club = found.first else { return nil }
        let recent = Timestamp.string(Date().addingTimeInterval(-6 * 3600))

        async let look = clubLook(clubId)
        async let members: [ClubMember] = client
            .from("club_memberships")
            .select(Reads.clubMemberColumns)
            .eq("club_id", value: cid)
            .order("joined_at")
            .execute()
            .value
        // RLS returns invites only to admins; members get an empty list.
        async let invites: [ClubInvite] = client
            .from("club_invites")
            .select(Reads.clubInviteColumns)
            .eq("club_id", value: cid)
            .is("revoked_at", value: nil)
            .gt("expires_at", value: Timestamp.string(Date()))
            .order("created_at", ascending: false)
            .execute()
            .value
        async let meetings: [Meeting] = client
            .from("meetings")
            .select(Reads.meetingColumns)
            .eq("club_id", value: cid)
            .gte("starts_at", value: recent)
            .order("starts_at")
            .limit(3)
            .execute()
            .value
        async let books: [ClubBook] = client
            .from("club_books")
            .select(Reads.clubBookColumns)
            .eq("club_id", value: cid)
            .in("status", values: ["current", "upcoming"])
            .order("created_at", ascending: false)
            .execute()
            .value

        let memberRows = try await members
        guard let myRole = memberRows.first(where: { $0.userId == me })?.role else { return nil }
        return ClubDetail(
            id: club.id,
            name: club.name,
            description: club.description,
            myRole: myRole,
            members: memberRows,
            invites: (try? await invites) ?? [],
            meetings: (try? await meetings) ?? [],
            books: try await books,
            look: await look
        )
    }

    func membersProgress(bookId: UUID, userIds: [UUID]) async throws -> [MemberProgress] {
        guard !userIds.isEmpty else { return [] }
        return try await client
            .from("user_books")
            .select("user_id, progress_percent, status, format")
            .eq("book_id", value: bookId.uuidString)
            .in("user_id", values: userIds.map(\.uuidString))
            .execute()
            .value
    }

    func createInvite(clubId: UUID, role: ClubRole, days: Int) async throws {
        struct New: Encodable {
            let club_id: UUID
            let role: String
            let expires_at: String
        }
        do {
            try await client
                .from("club_invites")
                .insert(New(club_id: clubId, role: role.rawValue, expires_at: Timestamp.string(Date().addingTimeInterval(Double(days) * 86400))), returning: .minimal)
                .execute()
        } catch {
            // RLS rejects non-admins, and admin invites from anyone but the owner.
            throw SocialError.message("You can't create that invite.")
        }
    }

    func revokeInvite(_ inviteId: UUID) async throws {
        struct Revoke: Encodable { let revoked_at: String }
        try await client.from("club_invites").update(Revoke(revoked_at: Timestamp.string(Date())), returning: .minimal).eq("id", value: inviteId.uuidString).execute()
    }

    /// A club's finished books, the last one read first, so their discussions stay reachable from the club page.
    func finishedClubBooks(clubId: UUID, limit: Int = 200) async throws -> [ClubBook] {
        try await client
            .from("club_books")
            .select(Reads.clubBookColumns)
            .eq("club_id", value: clubId.uuidString)
            .eq("status", value: "finished")
            // The last one the club read, not the last one added: a book from years ago can arrive
            // today. Ones nobody remembers the date of come last.
            .order("read_year", ascending: false, nullsFirst: false)
            .order("read_month", ascending: false, nullsFirst: false)
            .order("started_at", ascending: false, nullsFirst: false)
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    /// Admins put books the club read before Book Worms, or outside it, on its shelf. They arrive
    /// finished, so nobody gets an alert, and ones the club has already are left alone.
    func addPastClubBooks(clubId: UUID, books: [(book: BookCandidate, when: ClubPastBooks.When)]) async throws {
        struct Past: Encodable {
            let book_id: UUID
            let year: Int?
            let month: Int?
        }
        struct Params: Encodable {
            let p_club: UUID
            let p_books: [Past]
        }
        var past: [Past] = []
        for (book, when) in books {
            past.append(Past(book_id: try await bookId(of: book), year: when.year, month: when.month))
        }
        try await client.rpc("add_past_club_books", params: Params(p_club: clubId, p_books: past)).execute()
    }

    /// The book's id, added to the catalog first when a search brought it from outside.
    private func bookId(of candidate: BookCandidate) async throws -> UUID {
        if let id = candidate.bookId { return id }
        return try await upsertBook(candidate)
    }

    /// Admins say when the club read a finished book, and whether it's the club's favorite: there is one at most.
    func setClubBookDetails(clubId: UUID, book: ClubBook, when: ClubPastBooks.When, favorite: Bool) async throws {
        struct Dates: Encodable {
            let read_year: Int?
            let read_month: Int?
            enum CodingKeys: CodingKey { case read_year, read_month }
            // Written out so that "not sure" is sent as null: left out, it would change nothing.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(read_year, forKey: .read_year)
                try c.encode(read_month, forKey: .read_month)
            }
        }
        if when != book.when {
            struct Row: Decodable { let id: UUID }
            let rows: [Row] = try await client
                .from("club_books")
                .update(Dates(read_year: when.year, read_month: when.month))
                .eq("id", value: book.id.uuidString)
                .eq("club_id", value: clubId.uuidString)
                .select("id")
                .execute()
                .value
            if rows.isEmpty { throw SocialError.message("Only the owner and admins can change the club's shelf.") }
        }
        if favorite != (book.isFavorite == true) {
            struct Params: Encodable {
                let p_club_book: UUID
                let p_on: Bool
            }
            try await client.rpc("set_club_favorite", params: Params(p_club_book: book.id, p_on: favorite)).execute()
        }
    }

    /// Admins start a book from Up next: the one being read ends and this one starts, with the day
    /// to finish it by, and everyone in the club hears. All of it or nothing.
    func startClubBook(_ clubBookId: UUID, finishBy: String?) async throws {
        struct Params: Encodable {
            let p_club_book: UUID
            let p_finish_by: String?
        }
        try await client.rpc("start_club_book", params: Params(p_club_book: clubBookId, p_finish_by: finishBy)).execute()
    }

    /// Admins mark a club's book finished, or remove one from Up next.
    func setClubBookStatus(clubId: UUID, clubBookId: UUID, status: String) async throws {
        let cid = clubId.uuidString
        struct Status: Encodable { let status: String }
        if status == "remove" {
            try await client.from("club_books").delete(returning: .minimal).eq("id", value: clubBookId.uuidString).eq("club_id", value: cid).execute()
            return
        }
        try await client.from("club_books").update(Status(status: status), returning: .minimal)
            .eq("id", value: clubBookId.uuidString).eq("club_id", value: cid).execute()
    }

    // MARK: Books from search

    /// Book metadata from the website's search (Open Library, then Google Books).
    /// `suggest` asks for the instant half only: a saved answer or matches from Book Worms' own
    /// title index, never a wait on the outside catalogs. Shown until the full answer lands.
    func searchBooks(_ query: String, suggest: Bool = false) async throws -> [BookCandidate] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return [] }
        let token = try await client.auth.session.accessToken
        var components = URLComponents(url: AppConfig.webURL.appending(path: "api/v1/books/search"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "q", value: q)] + (suggest ? [URLQueryItem(name: "suggest", value: "1")] : [])
        var request = URLRequest(url: components.url!)
        // The instant half is only worth having quickly.
        if suggest { request.timeoutInterval = 3 }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Locale.preferredLanguages.prefix(3).joined(separator: ", "), forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        struct Body: Decodable { let results: [BookCandidate] }
        return try JSONDecoder().decode(Body.self, from: data).results
    }

    /// Finds or creates the catalog row for a search result.
    func upsertBook(_ c: BookCandidate) async throws -> UUID {
        struct Params: Encodable {
            let p_title: String
            let p_authors: [String]
            let p_subtitle: String?
            let p_cover_url: String?
            let p_published_year: Int?
            let p_page_count: Int?
            let p_isbn13: String?
            let p_open_library_id: String?
            let p_google_books_id: String?
        }
        return try await client
            .rpc("upsert_book", params: Params(
                p_title: c.title, p_authors: c.authors, p_subtitle: c.subtitle, p_cover_url: c.coverUrl,
                p_published_year: c.publishedYear, p_page_count: c.pageCount, p_isbn13: c.isbn13,
                p_open_library_id: c.openLibraryId, p_google_books_id: c.googleBooksId
            ))
            .execute()
            .value
    }

    /// Admins set the club's book: reading now (finishing the old one) or up next.
    func chooseClubBook(clubId: UUID, candidate: BookCandidate, status: String) async throws {
        try await chooseClubBook(clubId: clubId, bookId: try await upsertBook(candidate), status: status)
    }

    func chooseClubBook(clubId: UUID, bookId: UUID, status: String) async throws {
        struct Status: Encodable { let status: String }
        if status == "current" {
            // Picking the current book again leaves it be, or its "Reading since" would start over.
            try await client.from("club_books").update(Status(status: "finished"), returning: .minimal)
                .eq("club_id", value: clubId.uuidString).eq("status", value: "current").neq("book_id", value: bookId.uuidString).execute()
        }
        struct Row: Encodable {
            let club_id: UUID
            let book_id: UUID
            let status: String
        }
        do {
            try await client.from("club_books")
                .upsert(Row(club_id: clubId, book_id: bookId, status: status), onConflict: "club_id,book_id", returning: .minimal)
                .execute()
        } catch {
            throw SocialError.message("Only club admins can set the club's books.")
        }
    }

    /// Puts a book on the reader's own shelf (want to read, reading or finished today). A book
    /// that's already there moves to the chosen status instead of nothing happening.
    func shelve(candidate: BookCandidate, status: String, via: UsageStats.BookVia = .search) async throws -> ShelveOutcome {
        let bookId = try await upsertBook(candidate)
        return try await place(bookId: bookId, status: status, pages: candidate.pageCount, via: via)
    }

    /// Adds a book with this status, or moves it there when it's already on the shelf (Read to
    /// Reading now is a re-read). Says which, so the screen can tell the reader.
    func place(bookId: UUID, status: String, pages: Int? = nil, via: UsageStats.BookVia = .search) async throws -> ShelveOutcome {
        struct Existing: Decodable { let id: UUID; let status: String }
        let userId = try await currentUserId()
        let existing: [Existing] = try await client
            .from("user_books")
            .select("id, status")
            .eq("user_id", value: userId.uuidString)
            .eq("book_id", value: bookId.uuidString)
            .limit(1)
            .execute()
            .value
        guard let entry = existing.first else {
            try await shelve(bookId: bookId, status: status, pages: pages, via: via)
            return .added(bookId)
        }
        if entry.status == status { return .alreadyThere(bookId, status: status) }
        if status == "finished" {
            try await finishEarlier(shelfEntryId: entry.id, day: DateFormatting.day.string(from: Date()))
        } else {
            try await setStatus(shelfEntryId: entry.id, status: status)
        }
        return .moved(bookId, from: entry.status, to: status)
    }

    /// "Already read": shelves a book read before it was added, finished on `day` (YYYY-MM-DD)
    /// or on a date the reader doesn't remember (nil), with an optional rating (1–10). Like
    /// every past read it logs no progress, so it adds no reading time or streak days.
    func shelveAsRead(bookId: UUID, finishedOn day: String?, rating: Int?, via: UsageStats.BookVia = .bookPage) async throws {
        // Want-to-read first, so the finish goes through finish_book_earlier like the web
        // (straight to "finished" would stamp today's date).
        try await shelve(bookId: bookId, status: "want_to_read", via: via, countedAs: "finished")
        struct Row: Decodable { let id: UUID }
        let userId = try await currentUserId()
        let row: Row = try await client
            .from("user_books")
            .select("id")
            .eq("user_id", value: userId.uuidString)
            .eq("book_id", value: bookId.uuidString)
            .single()
            .execute()
            .value
        try await finishEarlier(shelfEntryId: row.id, day: day)
        if let rating {
            struct Rating: Encodable { let rating: Int }
            try await client
                .from("user_books")
                .update(Rating(rating: rating))
                .eq("id", value: row.id.uuidString)
                .execute()
        }
    }

    /// Puts a catalog book on the reader's shelf if it isn't there yet. Returns the book id.
    /// A book that's new to the shelf counts as Book.added: `via` says where it was added from,
    /// `countedAs` the status it ends up with when that isn't `status` (an already-read book).
    @discardableResult
    func shelve(bookId: UUID, status: String = "reading", pages: Int? = nil, via: UsageStats.BookVia, countedAs: String? = nil) async throws -> UUID {
        struct Row: Encodable {
            let book_id: UUID
            let status: String
            let total_pages: Int?
            let progress_percent: Double?
            let finished_on: String?
            enum CodingKeys: String, CodingKey { case book_id, status, total_pages, progress_percent, finished_on }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(book_id, forKey: .book_id)
                try c.encode(status, forKey: .status)
                try c.encode(total_pages, forKey: .total_pages)
                try c.encodeIfPresent(progress_percent, forKey: .progress_percent)
                try c.encodeIfPresent(finished_on, forKey: .finished_on)
            }
        }
        let today = DateFormatting.day.string(from: Date())
        let finished = status == "finished"
        // Only a row that was really added comes back (a book already there is left alone).
        struct Added: Decodable {
            struct Book: Decodable { let comic_kind: String? }
            let book: Book?
        }
        let added: [Added] = try await client
            .from("user_books")
            .upsert(Row(book_id: bookId, status: status, total_pages: pages, progress_percent: finished ? 100 : nil, finished_on: finished ? today : nil),
                    onConflict: "user_id,book_id", ignoreDuplicates: true)
            .select("book:books(comic_kind)")
            .execute()
            .value
        if let row = added.first {
            UsageStats.bookAdded(status: countedAs ?? status, via: via, comic: row.book?.comic_kind != nil)
        }
        return bookId
    }

    // MARK: Discussion

    func discussion(clubBookId: UUID) async throws -> Discussion? {
        let me = try await currentUserId()
        struct Row: Decodable {
            let id: UUID
            let clubId: UUID
            let status: String
            let bookId: UUID
            let finishBy: String?
            let book: BookSummary
            enum CodingKeys: String, CodingKey {
                case id, status, book
                case clubId = "club_id"
                case bookId = "book_id"
                case finishBy = "finish_by"
            }
        }
        let rows: [Row] = try await client
            .from("club_books")
            .select(Reads.discussionBookColumns)
            .eq("id", value: clubBookId.uuidString)
            .limit(1)
            .execute()
            .value
        guard let row = rows.first else { return nil }
        struct Params: Encodable { let p_club_book: UUID }
        async let comments: [DiscussionComment] = client
            .from("comments")
            .select(Reads.commentColumns)
            .eq("club_book_id", value: clubBookId.uuidString)
            .order("anchor_percent")
            .order("created_at")
            .limit(500)
            .execute()
            .value
        async let summary: [DiscussionSummary] = client.rpc("discussion_summary", params: Params(p_club_book: clubBookId)).execute().value
        async let passages = clubPassages(clubBookId: clubBookId)
        async let news = visitDiscussion(clubBookId: clubBookId)
        async let shelf: [MyShelfPosition] = client
            .from("user_books")
            .select("id, status, progress_percent, spoiler_shield, total_pages")
            .eq("user_id", value: me.uuidString)
            .eq("book_id", value: row.bookId.uuidString)
            .limit(1)
            .execute()
            .value
        return Discussion(
            clubBook: ClubBook(id: row.id, status: row.status, bookId: row.bookId, finishBy: row.finishBy, book: row.book),
            clubId: row.clubId,
            comments: try await comments,
            passages: try await passages.passages,
            summary: (try? await summary)?.first ?? .empty,
            myShelf: (try? await shelf)?.first,
            news: await news
        )
    }

    /// Records that the reader opened this discussion and says what is new since last time.
    /// Best effort: without it nothing is marked new.
    func visitDiscussion(clubBookId: UUID) async -> DiscussionNews {
        struct Params: Encodable { let p_club_book: UUID }
        let rows: [DiscussionNews]? = try? await client.rpc("visit_discussion", params: Params(p_club_book: clubBookId)).execute().value
        return rows?.first ?? .none
    }

    /// Adds or takes back your reaction to a comment.
    func setReaction(commentId: UUID, kind: String, on: Bool) async throws {
        if on {
            struct Row: Encodable { let comment_id: UUID; let kind: String }
            try await client.from("comment_reactions")
                .upsert(Row(comment_id: commentId, kind: kind), onConflict: "comment_id,user_id,kind", returning: .minimal, ignoreDuplicates: true)
                .execute()
        } else {
            let me = try await currentUserId()
            try await client.from("comment_reactions").delete()
                .eq("comment_id", value: commentId.uuidString)
                .eq("user_id", value: me.uuidString)
                .eq("kind", value: kind)
                .execute()
        }
    }

    /// Club, book and author are filled in by the database; a comment's anchor is raised to its
    /// parent's and its passage's.
    func postComment(clubBookId: UUID, parentId: UUID?, passageId: UUID? = nil, body: String, anchorPercent: Double, anchorLabel: String?) async throws {
        struct New: Encodable {
            let club_book_id: UUID
            let parent_id: UUID?
            let passage_id: UUID?
            let body: String
            let anchor_percent: Double
            let anchor_label: String?
        }
        let label = anchorLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await client.from("comments").insert(New(
                club_book_id: clubBookId,
                parent_id: parentId,
                passage_id: passageId,
                body: String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000)),
                anchor_percent: (min(100, max(0, anchorPercent)) * 100).rounded() / 100,
                anchor_label: label?.isEmpty == false ? String(label!.prefix(200)) : nil
            ), returning: .minimal).execute()
        } catch {
            throw SocialError.message(DiscussionCopy.postProblem(error, code: (error as? PostgrestError)?.code))
        }
        UsageStats.discussionPosted(parentId != nil ? .reply : .comment)
    }

    func editComment(_ id: UUID, body: String) async throws {
        struct Edit: Encodable { let body: String }
        try await client.from("comments").update(Edit(body: String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000))), returning: .minimal)
            .eq("id", value: id.uuidString).execute()
    }

    /// Authors delete their own (soft delete); club admins hide or unhide anyone's.
    func moderateComment(_ id: UUID, op: String) async throws {
        struct Change: Encodable {
            let op: String
            let now: String
            enum CodingKeys: String, CodingKey { case deleted_at, hidden_at }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                switch op {
                case "delete": try c.encode(now, forKey: .deleted_at)
                case "hide": try c.encode(now, forKey: .hidden_at)
                default: try c.encodeNil(forKey: .hidden_at)
                }
            }
        }
        try await client.from("comments").update(Change(op: op, now: Timestamp.string(Date())), returning: .minimal).eq("id", value: id.uuidString).execute()
    }

    /// Turns the spoiler shield off for one book, so all of its discussion shows.
    func setSpoilerShield(shelfEntryId: UUID, on: Bool) async throws {
        struct Shield: Encodable { let spoiler_shield: Bool }
        try await client.from("user_books").update(Shield(spoiler_shield: on), returning: .minimal).eq("id", value: shelfEntryId.uuidString).execute()
    }

    // MARK: Meetings

    func meetings(clubId: UUID) async throws -> (upcoming: [Meeting], past: [Meeting]) {
        let cutoff = Timestamp.string(Date().addingTimeInterval(-6 * 3600))
        let cid = clubId.uuidString
        async let upcoming: [Meeting] = client.from("meetings").select(Reads.meetingColumns).eq("club_id", value: cid).gte("starts_at", value: cutoff).order("starts_at").execute().value
        async let past: [Meeting] = client.from("meetings").select(Reads.meetingColumns).eq("club_id", value: cid).lt("starts_at", value: cutoff).order("starts_at", ascending: false).limit(20).execute().value
        return (try await upcoming, (try? await past) ?? [])
    }

    func meeting(_ id: UUID) async throws -> Meeting? {
        let rows: [Meeting] = try await client.from("meetings").select(Reads.meetingColumns).eq("id", value: id.uuidString).limit(1).execute().value
        return rows.first
    }

    /// Pressing the current answer again clears it (nil).
    func rsvp(meetingId: UUID, response: RsvpResponse?) async throws {
        let me = try await currentUserId()
        if let response {
            struct Row: Encodable {
                let meeting_id: UUID
                let user_id: UUID
                let response: String
            }
            try await client.from("meeting_rsvps")
                .upsert(Row(meeting_id: meetingId, user_id: me, response: response), onConflict: "meeting_id,user_id", returning: .minimal)
                .execute()
        } else {
            try await client.from("meeting_rsvps").delete(returning: .minimal).eq("meeting_id", value: meetingId.uuidString).eq("user_id", value: me.uuidString).execute()
        }
    }

    struct MeetingInput: Encodable {
        var club_id: UUID
        var title: String
        var starts_at: String
        var ends_at: String
        var timezone: String
        var location: String?
        var video_url: String?
        var notes: String?
        var club_book_id: UUID?

        enum CodingKeys: String, CodingKey { case club_id, title, starts_at, ends_at, timezone, location, video_url, notes, club_book_id }
        // Write nulls explicitly so clearing a field on edit sticks.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(club_id, forKey: .club_id)
            try c.encode(title, forKey: .title)
            try c.encode(starts_at, forKey: .starts_at)
            try c.encode(ends_at, forKey: .ends_at)
            try c.encode(timezone, forKey: .timezone)
            try c.encode(location, forKey: .location)
            try c.encode(video_url, forKey: .video_url)
            try c.encode(notes, forKey: .notes)
            try c.encode(club_book_id, forKey: .club_book_id)
        }
    }

    /// Creates or updates a meeting (admins only, enforced by RLS). Returns its id.
    func saveMeeting(id: UUID?, _ input: MeetingInput) async throws -> UUID {
        struct Id: Decodable { let id: UUID }
        if let id {
            let rows: [Id] = try await client.from("meetings").update(input).eq("id", value: id.uuidString).eq("club_id", value: input.club_id.uuidString).select("id").execute().value
            guard !rows.isEmpty else { throw SocialError.message("Only club admins can change meetings.") }
            return id
        }
        do {
            let row: Id = try await client.from("meetings").insert(input).select("id").single().execute().value
            return row.id
        } catch {
            throw SocialError.message("Only club admins can schedule meetings.")
        }
    }

    func deleteMeeting(_ id: UUID, clubId: UUID) async throws {
        try await client.from("meetings").delete(returning: .minimal).eq("id", value: id.uuidString).eq("club_id", value: clubId.uuidString).execute()
    }

    // MARK: Book rounds (ranked voting)

    func rounds(clubId: UUID) async throws -> [BookRound] {
        try await client.from("book_rounds").select(Reads.roundColumns).eq("club_id", value: clubId.uuidString)
            .order("created_at", ascending: false).limit(20).execute().value
    }

    /// The round open in a club, with your ballot and nominations in it: the Vote tile.
    func openRound(clubId: UUID) async throws -> ClubHub.Round? {
        let me = try await currentUserId()
        let rounds: [ClubHub.Round] = try await client.from("book_rounds").select(Reads.roundTurnColumns)
            .eq("club_id", value: clubId.uuidString).neq("status", value: "closed").eq("nominations.nominated_by", value: me.uuidString)
            .order("created_at", ascending: false).limit(1).execute().value
        return rounds.first
    }

    /// What the club's last vote picked, for its page while the book waits to be started.
    func lastPick(clubId: UUID) async throws -> LastPick? {
        let picks: [LastPick] = try await client.from("book_rounds").select(Reads.roundPickColumns)
            .eq("club_id", value: clubId.uuidString).eq("status", value: "closed")
            .order("created_at", ascending: false).limit(1).execute().value
        return picks.first
    }

    /// What's in one of `rounds`: its books, your ballot, and the count once it's closed.
    func roundDetail(_ round: BookRound?) async throws -> RoundDetail? {
        guard let round else { return nil }
        let id = round.id
        let me = try await currentUserId()
        struct Ballot: Decodable { let ranking: [UUID] }
        struct Params: Encodable { let p_round: UUID }
        async let noms: [Nomination] = client
            .from("round_nominations")
            .select(Reads.nominationColumns)
            .eq("round_id", value: id.uuidString)
            .order("created_at")
            .execute()
            .value
        async let ballot: [Ballot] = client.from("round_ballots").select("ranking").eq("round_id", value: id.uuidString).eq("user_id", value: me.uuidString).limit(1).execute().value
        async let voted = votesIn(round)
        var results: [RoundResult] = []
        if round.status == "closed" {
            do {
                results = try await client.rpc("round_results", params: Params(p_round: id)).execute().value
            } catch {
                results = []
            }
        }
        return RoundDetail(round: round, nominations: try await noms, myBallot: (try? await ballot)?.first?.ranking, results: results, voted: await voted)
    }

    private func votesIn(_ round: BookRound) async -> Int {
        guard round.status == "voting" else { return 0 }
        struct Params: Encodable { let p_round: UUID }
        let count: Int? = try? await client.rpc("round_votes_in", params: Params(p_round: round.id)).execute().value
        return count ?? 0
    }

    /// Opens nominations, with books from the club's wishlists in it or with none. With no name,
    /// the database calls it "January pick".
    func startRound(clubId: UUID, title: String, perMember: Int, books: [UUID] = []) async throws {
        struct Params: Encodable {
            let p_club: UUID
            let p_title: String
            let p_per_member: Int
            let p_books: [UUID]
        }
        do {
            try await client.rpc("start_round", params: Params(p_club: clubId, p_title: title, p_per_member: perMember, p_books: books)).execute()
        } catch let error as PostgrestError {
            // The website says the same (startRoundError in the vote page's actions.ts).
            let why = switch error.code {
            case "23505": "Finish the open round first."
            case "42501": "Only club admins can start a round."
            default: "Couldn't start the round. Try again."
            }
            throw SocialError.message(why)
        }
    }

    /// Nominating → voting → closed (picks the winner). `from` is the step the page showed, so a
    /// repeat tap can't skip one.
    func advanceRound(_ id: UUID, from status: String) async throws {
        struct Params: Encodable {
            let p_round: UUID
            let p_from: String
        }
        do {
            try await client.rpc("advance_round", params: Params(p_round: id, p_from: status)).execute()
        } catch let error as PostgrestError {
            // The website says the same (advanceRoundError in the vote page's actions.ts).
            throw SocialError.message(
                error.message.contains("at least one") ? "Nominate at least one book first."
                    : error.message.contains("nobody has voted") ? "Nobody has voted yet, so there's no winner to pick."
                    : "Couldn't move the round on.")
        }
    }

    /// From voting back to nominations: the books stay, the votes so far don't.
    func reopenNominations(_ id: UUID) async throws {
        struct Params: Encodable { let p_round: UUID }
        do {
            try await client.rpc("reopen_nominations", params: Params(p_round: id)).execute()
        } catch is PostgrestError {
            throw SocialError.message("Couldn't go back to nominations. Try again.")
        }
    }

    func cancelRound(_ id: UUID, clubId: UUID) async throws {
        try await client.from("book_rounds").delete(returning: .minimal).eq("id", value: id.uuidString).eq("club_id", value: clubId.uuidString).execute()
    }

    func nominate(roundId: UUID, candidate: BookCandidate, pitch: String?) async throws {
        try await nominate(roundId: roundId, bookId: try await upsertBook(candidate), pitch: pitch)
    }

    func nominate(roundId: UUID, bookId: UUID, pitch: String?) async throws {
        struct New: Encodable {
            let round_id: UUID
            let book_id: UUID
            let pitch: String?
        }
        let text = pitch?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await client.from("round_nominations")
                .insert(New(round_id: roundId, book_id: bookId, pitch: text?.isEmpty == false ? String(text!.prefix(500)) : nil), returning: .minimal)
                .execute()
        } catch let error as PostgrestError {
            throw SocialError.message(
                error.code == "23505" ? "That book is already nominated."
                    : error.message.contains("all your nominations") ? "You've used all your nominations for this round."
                    : "Nominations are closed for this round.")
        }
    }

    func withdrawNomination(_ id: UUID) async throws {
        try await client.from("round_nominations").delete(returning: .minimal).eq("id", value: id.uuidString).execute()
    }

    func castBallot(roundId: UUID, ranking: [UUID]) async throws {
        struct Row: Encodable {
            let round_id: UUID
            let ranking: [UUID]
        }
        do {
            try await client.from("round_ballots").upsert(Row(round_id: roundId, ranking: ranking), onConflict: "round_id,user_id", returning: .minimal).execute()
        } catch let error as PostgrestError {
            throw SocialError.message(BookVote.ballotError(error.code))
        }
    }

    // MARK: Polls

    func polls(clubId: UUID, limit: Int = 10) async throws -> [Poll] {
        try await client
            .from("polls")
            .select(Reads.pollColumns)
            .eq("club_id", value: clubId.uuidString)
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    func createPoll(clubId: UUID, question: String, options: [String], allowMultiple: Bool) async throws {
        struct Params: Encodable {
            let p_club: UUID
            let p_question: String
            let p_options: [String]
            let p_allow_multiple: Bool
        }
        let opts = options.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)) }.filter { !$0.isEmpty }
        guard opts.count >= 2 else { throw SocialError.message("Add at least two options.") }
        do {
            try await client.rpc("create_poll", params: Params(p_club: clubId, p_question: String(question.prefix(300)), p_options: Array(opts.prefix(10)), p_allow_multiple: allowMultiple)).execute()
        } catch {
            throw SocialError.message("Couldn't create the poll.")
        }
    }

    /// A single-choice poll swaps the previous vote in the database.
    func vote(optionId: UUID, on: Bool) async throws {
        if on {
            struct New: Encodable { let option_id: UUID }
            try await client.from("poll_votes").insert(New(option_id: optionId), returning: .minimal).execute()
        } else {
            let me = try await currentUserId()
            try await client.from("poll_votes").delete(returning: .minimal).eq("option_id", value: optionId.uuidString).eq("user_id", value: me.uuidString).execute()
        }
    }

    func closePoll(_ id: UUID) async throws {
        struct Close: Encodable { let closed_at: String }
        try await client.from("polls").update(Close(closed_at: Timestamp.string(Date())), returning: .minimal).eq("id", value: id.uuidString).execute()
    }

    func deletePoll(_ id: UUID) async throws {
        try await client.from("polls").delete(returning: .minimal).eq("id", value: id.uuidString).execute()
    }

    // MARK: Club moderation

    /// Reports about a club's content, for its admins (RLS returns nothing to others).
    func clubReports(clubId: UUID) async throws -> ClubReports {
        let reports: [ClubReport] = try await client
            .from("reports")
            .select(Reads.reportColumns)
            .eq("club_id", value: clubId.uuidString)
            .order("status")
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
        let ids = reports.filter { $0.subjectType == "comment" }.map(\.subjectId.uuidString)
        var comments: [UUID: DiscussionComment] = [:]
        if !ids.isEmpty {
            let rows: [DiscussionComment] = (try? await client
                .from("comments")
                .select(Reads.reportedCommentColumns)
                .in("id", values: ids)
                .execute()
                .value) ?? []
            for c in rows { comments[c.id] = c }
        }
        var messages: [UUID: ReportedMessage] = [:]
        if reports.contains(where: { $0.subjectType == "message" && $0.status == "open" }) {
            struct Params: Encodable { let p_club: UUID }
            let rows: [ReportedMessage] = (try? await client
                .rpc("club_message_reports", params: Params(p_club: clubId))
                .execute()
                .value) ?? []
            for m in rows { messages[m.reportId] = m }
        }
        return ClubReports(reports: reports, comments: comments, messages: messages)
    }

    func openReportCount(clubId: UUID) async -> Int {
        let count = try? await client.from("reports").select("id", head: true, count: .exact)
            .eq("club_id", value: clubId.uuidString).eq("status", value: "open").execute().count
        return count ?? 0
    }

    /// Club admins close a report, optionally hiding the comment or message it's about.
    func resolveReport(_ id: UUID, clubId: UUID, status: String, hideComment: UUID? = nil, hideMessage: UUID? = nil) async throws {
        if let hideComment { try await moderateComment(hideComment, op: "hide") }
        if let hideMessage { try await self.hideMessage(hideMessage, hidden: true) }
        struct Status: Encodable { let status: String }
        try await client.from("reports").update(Status(status: status), returning: .minimal)
            .eq("id", value: id.uuidString).eq("club_id", value: clubId.uuidString).execute()
    }
}
