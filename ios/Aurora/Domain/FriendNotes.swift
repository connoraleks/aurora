import Foundation

/// Friends and books: recommending a book to a friend, leaving a note that waits at a spot
/// in a book, and buddy reads. The database decides who sees what and when (friend_notes
/// RLS, waiting_notes(), buddy_read()); this holds the limits and the wording. Mirrors
/// src/domain/friend-notes.ts.
enum FriendNoteRules {
    static let noteMax = 280
    /// Readers in one buddy read, the starter included. Bigger groups are what clubs are for.
    static let buddyReadMax = 20
    /// Days a reached note stays on the Friends tab.
    static let reachedDays = 14
}

/// A recommendation, or a note at a spot the viewer may read (their own, or one they've reached).
struct FriendNote: Decodable, Identifiable, Hashable {
    enum Kind: String, Decodable { case recommend, spot }

    let id: UUID
    let kind: Kind
    let percent: Double?
    let body: String?
    let createdAt: String
    let reachedAt: String?
    /// "added" or "dismissed", for a recommendation the friend has answered.
    let outcome: String?
    let author: Person?
    let recipient: Person?
    let book: SpaceBook?

    enum CodingKeys: String, CodingKey {
        case id, kind, percent, body, outcome, author, recipient, book
        case createdAt = "created_at"
        case reachedAt = "reached_at"
    }

    init(id: UUID, kind: Kind, percent: Double? = nil, body: String? = nil, createdAt: String = "", reachedAt: String? = nil,
         outcome: String? = nil, author: Person? = nil, recipient: Person? = nil, book: SpaceBook? = nil) {
        self.id = id
        self.kind = kind
        self.percent = percent
        self.body = body
        self.createdAt = createdAt
        self.reachedAt = reachedAt
        self.outcome = outcome
        self.author = author
        self.recipient = recipient
        self.book = book
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(Kind.self, forKey: .kind)
        percent = try c.decodeIfPresent(Double.self, forKey: .percent)
        let text = try c.decodeIfPresent(String.self, forKey: .body)
        body = (text?.isEmpty ?? true) ? nil : text
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        reachedAt = try c.decodeIfPresent(String.self, forKey: .reachedAt)
        outcome = try c.decodeIfPresent(String.self, forKey: .outcome)
        author = try? c.decodeIfPresent(Person.self, forKey: .author)
        recipient = try? c.decodeIfPresent(Person.self, forKey: .recipient)
        book = try? c.decodeIfPresent(SpaceBook.self, forKey: .book)
    }
}

/// A note further on: who left it and where, never its words. A row of waiting_notes().
struct WaitingNote: Decodable, Identifiable, Hashable {
    let id: UUID
    let createdAt: String
    let percent: Double
    let book: SpaceBook
    let author: Person

    enum CodingKeys: String, CodingKey {
        case id, percent
        case createdAt = "created_at"
        case bookId = "book_id", bookTitle = "book_title", bookAuthors = "book_authors", bookCoverUrl = "book_cover_url"
        case authorId = "author_id", authorUsername = "author_username"
        case authorDisplayName = "author_display_name", authorAvatarUrl = "author_avatar_url"
    }

    init(id: UUID, createdAt: String = "", percent: Double, book: SpaceBook, author: Person) {
        self.id = id
        self.createdAt = createdAt
        self.percent = percent
        self.book = book
        self.author = author
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        percent = try c.decode(Double.self, forKey: .percent)
        book = SpaceBook(
            id: try c.decode(UUID.self, forKey: .bookId),
            title: try c.decode(String.self, forKey: .bookTitle),
            authors: try c.decodeIfPresent([String].self, forKey: .bookAuthors) ?? [],
            coverUrl: try c.decodeIfPresent(String.self, forKey: .bookCoverUrl)
        )
        let username = try c.decode(String.self, forKey: .authorUsername)
        author = Person(
            id: try c.decode(UUID.self, forKey: .authorId),
            username: username,
            displayName: try c.decodeIfPresent(String.self, forKey: .authorDisplayName) ?? username,
            avatarUrl: try c.decodeIfPresent(String.self, forKey: .authorAvatarUrl)
        )
    }
}

struct BuddyMember: Decodable, Identifiable, Hashable {
    let id: UUID
    let username: String
    let displayName: String
    let avatarUrl: String?
    /// "invited" or "joined".
    let status: String
    /// "host", "cohost" or "reader".
    let role: String
    /// Nil unless you and they have both joined.
    let percent: Double?
    /// They finished and rated it.
    let rated: Bool
    /// Their rating (1-10), only once you've finished too (or it's yours).
    let rating: Int?

    var joined: Bool { status == "joined" }
    var person: Person { Person(id: id, username: username, displayName: displayName, avatarUrl: avatarUrl) }

    enum CodingKeys: String, CodingKey {
        case id, username, status, role, percent, rated, rating
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
    }

    init(id: UUID, username: String, displayName: String, avatarUrl: String? = nil, status: String, role: String = "reader",
         percent: Double? = nil, rated: Bool = false, rating: Int? = nil) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.avatarUrl = avatarUrl
        self.status = status
        self.role = role
        self.percent = percent
        self.rated = rated
        self.rating = rating
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        username = try c.decode(String.self, forKey: .username)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? username
        avatarUrl = try c.decodeIfPresent(String.self, forKey: .avatarUrl)
        status = try c.decode(String.self, forKey: .status)
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? "reader"
        percent = try c.decodeIfPresent(Double.self, forKey: .percent)
        rated = try c.decodeIfPresent(Bool.self, forKey: .rated) ?? false
        rating = try c.decodeIfPresent(Int.self, forKey: .rating)
    }
}

/// What buddy_read() / my_buddy_reads() return, one read.
struct BuddyRead: Decodable, Identifiable, Hashable {
    let id: UUID
    let createdAt: String
    let ended: Bool
    /// "invited" or "joined".
    let myStatus: String
    /// "host", "cohost" or "reader".
    let myRole: String
    /// The inviter's name, while the invitation is open.
    let invitedBy: String?
    /// Date-only, YYYY-MM-DD.
    let startsOn: String?
    let endsOn: String?
    let book: SpaceBook
    let weeks: [BuddySchedule.Week]
    let members: [BuddyMember]

    var joined: Bool { myStatus == "joined" }
    /// Hosts and co-hosts set the dates and the schedule, name co-hosts and take people out.
    var isHost: Bool { joined && myRole != "reader" && !ended }

    enum CodingKeys: String, CodingKey {
        case id, ended, book, members, weeks
        case createdAt = "created_at"
        case myStatus = "my_status"
        case myRole = "my_role"
        case invitedBy = "invited_by"
        case startsOn = "starts_on"
        case endsOn = "ends_on"
    }

    init(id: UUID, createdAt: String = "", ended: Bool = false, myStatus: String, myRole: String = "reader", invitedBy: String? = nil,
         startsOn: String? = nil, endsOn: String? = nil, book: SpaceBook, weeks: [BuddySchedule.Week] = [], members: [BuddyMember]) {
        self.id = id
        self.createdAt = createdAt
        self.ended = ended
        self.myStatus = myStatus
        self.myRole = myRole
        self.invitedBy = invitedBy
        self.startsOn = startsOn
        self.endsOn = endsOn
        self.book = book
        self.weeks = weeks
        self.members = members
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        ended = try c.decodeIfPresent(Bool.self, forKey: .ended) ?? false
        myStatus = try c.decode(String.self, forKey: .myStatus)
        myRole = try c.decodeIfPresent(String.self, forKey: .myRole) ?? "reader"
        invitedBy = try c.decodeIfPresent(String.self, forKey: .invitedBy)
        startsOn = try c.decodeIfPresent(String.self, forKey: .startsOn).map { String($0.prefix(10)) }
        endsOn = try c.decodeIfPresent(String.self, forKey: .endsOn).map { String($0.prefix(10)) }
        book = try c.decode(SpaceBook.self, forKey: .book)
        weeks = (try? c.decodeIfPresent([BuddySchedule.Week].self, forKey: .weeks)) ?? []
        members = try c.decodeIfPresent([BuddyMember].self, forKey: .members) ?? []
    }
}

/// Everything between the viewer and their friends about one book.
struct BookFriendNotes: Equatable {
    /// Recommendations and reached notes from friends, newest first.
    var received: [FriendNote] = []
    var sent: [FriendNote] = []
    var waiting: [WaitingNote] = []
    /// Running buddy reads of this book the viewer is in or invited to.
    var buddyReads: [BuddyRead] = []

    var isEmpty: Bool { received.isEmpty && sent.isEmpty && waiting.isEmpty && buddyReads.isEmpty }
}

/// The Friends tab: open recommendations, notes waiting or just reached, and buddy reads.
struct FriendInbox: Equatable {
    var recommendations: [FriendNote] = []
    var reached: [FriendNote] = []
    var waiting: [WaitingNote] = []
    var buddyReads: [BuddyRead] = []

    var isEmpty: Bool { recommendations.isEmpty && reached.isEmpty && waiting.isEmpty && buddyReads.isEmpty }
}

/// Opens a buddy read's screen.
struct BuddyReadRoute: Hashable, Codable {
    let id: UUID
}

enum FriendNoteCopy {
    /// "45%", "the start", "the end".
    static func spotLabel(_ percent: Double) -> String {
        if percent <= 0 { return "the start" }
        if percent >= 100 { return "the end" }
        // Where a note waits, so it rounds up like "Opens when you reach" below.
        return "\(Percent.reach(percent))%"
    }

    /// "Opens when you reach 45%" / "Opens when you finish".
    static func waitingLine(_ percent: Double) -> String {
        if percent >= 100 { return "Opens when you finish" }
        if percent <= 0 { return "Opens when you start" }
        return "Opens when you reach \(Percent.reach(percent))%"
    }

    /// What the sender sees under a note they left: has the friend got there yet?
    static func sentStatus(_ note: FriendNote, firstName: String) -> String {
        if note.kind == .recommend { return note.outcome == "added" ? "\(firstName) has it in their library" : "Sent" }
        return note.reachedAt != nil ? "\(firstName) reached it" : "Waiting for \(firstName) at \(spotLabel(note.percent ?? 0))"
    }

    static func firstName(_ name: String) -> String {
        name.split(separator: " ").first.map(String.init) ?? name
    }

    /// "With Sam and Jo", or who invited you.
    static func buddySummary(_ read: BuddyRead, viewerId: UUID?) -> String {
        if read.myStatus == "invited" { return read.invitedBy.map { "\($0) invited you" } ?? "You're invited" }
        let names = read.members.filter { $0.id != viewerId }.map { firstName($0.displayName) }
        if names.isEmpty { return "Waiting for friends to join" }
        let list = names.count <= 2 ? names.joined(separator: " and ") : "\(names.dropLast().joined(separator: ", ")) and \(names[names.count - 1])"
        return "With \(list)"
    }

    /// One line about the schedule for a buddy read's row: "This week: Chapters 6–10",
    /// "Starts Jan 5", "Finish by Feb 1". `today` is YYYY-MM-DD.
    static func weekLine(_ read: BuddyRead, today: String) -> String? {
        if let i = BuddySchedule.currentWeek(read.weeks, today: today) { return "This week: \(read.weeks[i].label)" }
        if let s = read.startsOn, today < s, let d = DateFormatting.monthDay(s) { return "Starts \(d)" }
        if let e = read.endsOn, today <= e, let d = DateFormatting.monthDay(e) { return "Finish by \(d)" }
        return nil
    }

    /// "Finished · 4.5★", "Finished", "40%", "Invited".
    static func standing(_ member: BuddyMember) -> String {
        if !member.joined { return "Invited" }
        guard let percent = member.percent else { return "Not started" }
        if percent >= 100 { return member.rating.map { "Finished · \(stars($0))" } ?? "Finished" }
        return Percent.text(percent)
    }

    /// 9 → "4.5★", 8 → "4★" (ratings are half stars, 1-10).
    static func stars(_ rating10: Int) -> String {
        rating10 % 2 == 0 ? "\(rating10 / 2)★" : String(format: "%.1f★", Double(rating10) / 2)
    }

    static func roleLabel(_ role: String) -> String? {
        switch role {
        case "host": "Host"
        case "cohost": "Co-host"
        default: nil
        }
    }

    /// People whose reviews of this book stay hidden: everyone in a running buddy read of it
    /// with the viewer, until the viewer has finished it. Mirrors buddiesHidingReviews() on the web.
    static func buddiesHidingReviews(_ reads: [BuddyRead], bookId: UUID, me: UUID?) -> Set<UUID> {
        guard let me else { return [] }
        var ids = Set<UUID>()
        for read in reads where read.book.id == bookId && read.joined {
            if (read.members.first { $0.id == me }?.percent ?? 0) >= 100 { continue }
            for m in read.members where m.joined && m.id != me { ids.insert(m.id) }
        }
        return ids
    }

    /// Members in reading order: furthest first, people still invited last.
    static func standings(_ read: BuddyRead) -> [BuddyMember] {
        read.members.sorted { a, b in
            if a.joined != b.joined { return a.joined }
            let (pa, pb) = (a.percent ?? -1, b.percent ?? -1)
            if pa != pb { return pa > pb }
            return a.displayName.localizedCompare(b.displayName) == .orderedAscending
        }
    }

    /// The short answer on a book's "Friends" row in More.
    static func rowValue(_ n: BookFriendNotes) -> String {
        if !n.waiting.isEmpty { return n.waiting.count == 1 ? "1 note waiting" : "\(n.waiting.count) notes waiting" }
        if !n.buddyReads.isEmpty { return "Buddy read" }
        if !n.received.isEmpty { return n.received.count == 1 ? "1 from a friend" : "\(n.received.count) from friends" }
        if !n.sent.isEmpty { return "\(n.sent.count) sent" }
        return "Recommend or read together"
    }

    /// "Recommended to 2 friends." after a send.
    static func sentMessage(kind: FriendNote.Kind, count: Int) -> String {
        let who = count == 1 ? "1 friend" : "\(count) friends"
        return kind == .recommend ? "Recommended to \(who)." : "Note left for \(who). They'll see it when they get there."
    }

    /// What the database's limits and policies mean, in words.
    static func error(_ message: String) -> String {
        if message.contains("friend_note_rate_limit") { return "You've sent a lot today. Try again tomorrow." }
        if message.contains("friend_notes_one_recommendation") { return "You've already recommended this book to them." }
        if message.contains("row-level security") { return "You can only send this to a friend." }
        if message.contains("not_friends") { return "You can only invite friends." }
        if message.contains("buddy_read_full") { return "A buddy read holds \(FriendNoteRules.buddyReadMax) readers. For a bigger group, start a club." }
        if message.contains("not_host") { return "Only the hosts can change that." }
        if message.contains("buddy_read_dates") { return "Pick a finish date after the start, within a year." }
        if message.contains("buddy_schedule_invalid") { return "That schedule doesn't fit the dates. Split it again." }
        if message.contains("buddy_read_limit") { return "You can be in ten buddy reads at once. Leave one first." }
        if message.contains("buddy_read_alone") { return "Pick at least one friend." }
        if message.contains("no invitation") || message.contains("not in that buddy read") { return "That buddy read isn't open to you anymore." }
        return "That didn't go through. Try again."
    }

    /// Splits the viewer's notes for the Friends tab: open recommendations, and notes reached lately.
    static func inbox(notes: [FriendNote], me: UUID, now: Date = Date()) -> (recommendations: [FriendNote], reached: [FriendNote]) {
        let mine = notes.filter { $0.recipient?.id == me }
        let cutoff = now.addingTimeInterval(-Double(FriendNoteRules.reachedDays) * 86_400)
        let recs = mine.filter { $0.kind == .recommend && $0.outcome == nil }
        let reached = mine
            .filter { n in n.kind == .spot && (n.reachedAt.flatMap(ISO8601.parse).map { $0 >= cutoff } ?? false) }
            .sorted { ($0.reachedAt ?? "") > ($1.reachedAt ?? "") }
        return (recs, reached)
    }
}
