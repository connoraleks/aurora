import Foundation

/// Messages: a club's chat and private messages between friends. What the database hands out,
/// and how the app puts it into words and rows. Mirrors src/domain/chat.ts: keep the wording
/// and the rules in step (ChatTests repeats the website's test cases).
///
/// Who may read what is never decided here: a message comes without its words when it isn't the
/// reader's to read yet, and `state` says why.
struct ChatMessage: Decodable, Identifiable, Hashable {
    enum State: String {
        /// Only an open message has words. `hidden` was taken down by a club admin.
        case open, covered, deleted, hidden
    }

    struct Reaction: Decodable, Hashable {
        let kind: String
        let count: Int
        let mine: Bool
    }

    struct Reply: Decodable, Hashable {
        let id: UUID
        let state: State
        let authorName: String?
        let body: String?

        enum CodingKeys: String, CodingKey {
            case id, state, body
            case authorName = "author_name"
        }
    }

    let id: UUID
    /// "text", or "event" for a line the club's own news adds.
    var kind = "text"
    var state: State = .open
    let createdAt: String
    var editedAt: String?
    var author: Person?
    var body: String?
    /// The sending app's own id for it, on your messages only.
    var clientId: UUID?
    var event: ChatEvent?
    /// Taken down for everyone but the club's admins, one of whom is reading it.
    var hidden = false
    var book: BookSummary?
    var percent: Double?
    /// Someone other than its writer marked it as a spoiler.
    var coveredByOther = false
    /// Covered, about a book the reader doesn't have: they may read it anyway.
    var canReveal = false
    var reply: Reply?
    var reactions: [Reaction] = []

    var isEvent: Bool { kind == "event" }
    var authorName: String { author?.displayName ?? Chat.formerMember }

    enum CodingKeys: String, CodingKey {
        case id, kind, state, author, body, event, hidden, book, percent, reply, reactions
        case createdAt = "created_at"
        case editedAt = "edited_at"
        case clientId = "client_id"
        case coveredByOther = "covered_by_other"
        case canReveal = "can_reveal"
    }
}

extension ChatMessage.State: Decodable {
    /// A state added after this version of the app shows as hidden, never as empty words.
    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .hidden
    }
}

/// A line the club's own news adds to its chat.
struct ChatEvent: Decodable, Hashable {
    let type: String
    var title: String?
    var meetingId: UUID?
    var startsAt: String?
    var bookId: UUID?
    var status: String?
    /// A meeting that is gone: its line has no time and no page of its own.
    var canceled: Bool?

    enum CodingKeys: String, CodingKey {
        case type, title, status, canceled
        case meetingId = "meeting_id"
        case startsAt = "starts_at"
        case bookId = "book_id"
    }
}

/// A book a message can be about, with how far you are in it.
struct ChatPlace: Decodable, Identifiable, Hashable {
    let id: UUID
    let title: String
    let authors: [String]
    let coverUrl: String?
    let percent: Double

    var coverURL: URL? { coverUrl.flatMap { URL(string: $0) } }

    enum CodingKeys: String, CodingKey {
        case id, title, authors, percent
        case coverUrl = "cover_url"
    }
}

struct Conversation: Decodable, Identifiable, Hashable {
    /// Whether you can write here, and why not.
    enum Writing: String {
        case yes
        case notFriends = "not_friends"
        case offMe = "off_me"
        case offThem = "off_them"
        case no
    }

    struct Club: Decodable, Hashable {
        let id: UUID
        let name: String
        let role: ClubRole
        let members: Int
        var book: BookSummary?
    }

    let id: UUID
    /// "club" or "friends".
    let kind: String
    let at: String
    var muted = false
    var unread = 0
    var writing: Writing = .yes
    var last: ChatMessage?
    var club: Club?
    var friend: Person?
    /// What the book button offers. Only on an opened conversation.
    var books: [ChatPlace]?

    var isClub: Bool { kind == "club" }
    var name: String { club?.name ?? friend?.displayName ?? Chat.formerMember }
}

extension Conversation.Writing: Decodable {
    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .no
    }
}

struct MessagePage: Decodable, Hashable {
    /// Where the page before it starts.
    struct Start: Decodable, Hashable {
        let before: String
        let beforeId: UUID

        enum CodingKeys: String, CodingKey {
            case before
            case beforeId = "before_id"
        }
    }

    /// Newest first.
    let messages: [ChatMessage]
    /// Nil at the very beginning.
    var next: Start?
}

enum Chat {
    /// The longest message (messages_body).
    static let messageLimit = 2000
    static let page = 50
    static let conversationPage = 30
    /// How often an open chat asks for news while the live signal isn't connected.
    static let poll: Duration = .seconds(30)
    static let formerMember = "Former member"

    // MARK: Words

    /// In a covered message's place.
    static func coverLine(_ title: String, percent: Double) -> String {
        if percent >= 100 { return "About \(title). Opens when you finish it." }
        if percent <= 0 { return "About \(title). Opens when you start it." }
        return "About \(title). Opens when you reach \(Percent.reach(percent))%."
    }

    /// Under the book picked for the message being written.
    static func coverHint(_ percent: Double) -> String {
        if percent >= 100 { return "Covered for anyone who hasn't finished" }
        if percent <= 0 { return "Covered for anyone who doesn't have it" }
        return "Covered for anyone who hasn't reached \(Percent.reach(percent))%"
    }

    /// Where you are in a book the book button offers.
    static func placeLine(_ percent: Double) -> String {
        percent >= 100 ? "You've finished it" : percent > 0 ? "You're at \(Percent.text(percent))" : "Not started"
    }

    /// In place of a message, or of the words a reply quotes, when they can't be read.
    static func gone(_ state: ChatMessage.State) -> String {
        switch state {
        case .open: ""
        case .covered: "About a part you haven't reached"
        case .deleted: "Message deleted"
        case .hidden: "Hidden by a club admin"
        }
    }

    /// The line under a conversation's name in the Messages list.
    static func preview(_ c: Conversation, me: UUID?, filter: Bool, zone: TimeZone = .current) -> String {
        guard let m = c.last else { return "No messages yet" }
        let mine = m.author != nil && m.author?.id == me
        let name = mine ? "You" : m.authorName
        if m.isEvent { return m.event.map { eventLine($0, name: name, zone: zone) } ?? news }
        switch m.state {
        case .deleted, .hidden:
            return gone(m.state)
        case .covered:
            let title = m.book?.title ?? "a book"
            return c.isClub ? "\(name) wrote about \(title)" : "Wrote about \(title)"
        case .open:
            let words = shown(m, mine: mine, filter: filter)
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return mine || c.isClub ? "\(name): \(words)" : words
        }
    }

    /// An open message's words, with strong language masked in other people's when the reader asks for it.
    static func shown(_ m: ChatMessage, mine: Bool, filter: Bool) -> String {
        mine ? (m.body ?? "") : DiscussionCopy.display(m.body ?? "", filter: filter)
    }

    /// For a kind of news added after this version of the app.
    private static let news = "News from the club"

    static func eventLine(_ event: ChatEvent, name: String, zone: TimeZone = .current) -> String {
        let title = event.title ?? ""
        func or(_ fallback: String) -> String { title.isEmpty ? fallback : title }
        switch event.type {
        case "meeting":
            if event.canceled == true { return "\(name) scheduled \(or("a meeting")), now canceled" }
            let when = event.startsAt.flatMap(Timestamp.date).map { ", " + DateFormatting.text($0, "EEE, MMM d, h:mm a", zone: zone) } ?? ""
            return "\(name) scheduled \(or("a meeting"))\(when)"
        case "nominating":
            return "Nominations are open for \(or("the next book"))"
        case "voting":
            return "Voting is open for \(or("the next book"))"
        case "poll":
            return "\(name) started a poll: \(title)"
        case "book":
            if event.status == "current" { return "The club is now reading \(title)" }
            return event.status == "finished" ? "\(name) added \(title) to past books" : "\(name) added \(title) to the reading list"
        case "joined":
            return "\(name) joined"
        default:
            return news
        }
    }

    /// The page a line of news leads to.
    static func eventDestination(_ event: ChatEvent, clubId: UUID, author: Person?) -> AppNotification.Destination? {
        switch event.type {
        case "meeting": .club(event.meetingId.map { .meeting(clubId: clubId, meetingId: $0) } ?? .meetings(clubId))
        case "nominating", "voting": .club(.vote(clubId))
        case "poll": .club(.polls(clubId))
        case "book": event.bookId.map { .book($0) }
        case "joined": author.map { .person($0.username) }
        default: nil
        }
    }

    /// In the writing box's place when you can't write, or nil when you can.
    static func writingNote(_ writing: Conversation.Writing, name: String) -> String? {
        switch writing {
        case .yes: nil
        case .notFriends: "You and \(name) aren't friends on Book Worms, so you can't message each other."
        case .offMe: "You turned messages off in Settings."
        case .offThem: "\(name) isn't taking messages right now."
        case .no: "You can't write here anymore."
        }
    }

    /// Why a message wasn't sent, from the database's error code when it has a reason of its own.
    static func sendProblem(_ error: Error, code: String?) -> String {
        switch code {
        case "54000": "That's a lot of messages at once. Wait a moment, then try again."
        case "42501": "You can't write here right now."
        case "P0002": "The message you replied to is gone."
        default: "Not sent. " + ErrorText.reason(error, unknown: "Try again.")
        }
    }

    /// The start of a chat, above its first message.
    static func intro(_ c: Conversation) -> String {
        let start = c.isClub
            ? "This is the start of \(c.name)'s chat. Members can read all of it."
            : "This is the start of your messages with \(c.name). Only the two of you can read them."
        return start + " Pick a book with the book button to keep a message covered until the other\(c.isClub ? "s get" : " gets") there."
    }

    /// The line under a chat's name: only what the name doesn't say, so none for most friends (their
    /// @name is on their page).
    /// `short` leaves out the members where there's a book to name.
    static func subtitle(_ c: Conversation, short: Bool = false) -> String? {
        let parts: [String?] = [
            short && c.club?.book != nil ? nil : c.club.map { "\($0.members) \($0.members == 1 ? "member" : "members")" },
            c.club?.book.map { "Reading \($0.title)" },
            c.muted ? "Muted" : nil,
        ]
        return line(parts)
    }

    /// Reactions after your tap on one, before the database has answered.
    static func toggled(_ reactions: [ChatMessage.Reaction], kind: String, on: Bool) -> [ChatMessage.Reaction] {
        guard let i = reactions.firstIndex(where: { $0.kind == kind }) else {
            return on ? reactions + [ChatMessage.Reaction(kind: kind, count: 1, mine: true)] : reactions
        }
        var next = reactions
        let was = reactions[i]
        guard was.mine != on else { return reactions }
        let count = was.count + (on ? 1 : -1)
        if count > 0 { next[i] = ChatMessage.Reaction(kind: kind, count: count, mine: on) } else { next.remove(at: i) }
        return next
    }

    /// What a report about a message takes along.
    static func reportNote(inClub: Bool) -> String {
        inClub
            ? "The club's admins will see this message. The Book Worms team will also see up to five before it."
            : "The Book Worms team will see this message and up to five before it."
    }

    struct Part: Hashable {
        let text: String
        var url: URL?
    }

    private static let address = try? NSRegularExpression(pattern: #"https?://[^\s<>"]+"#, options: .caseInsensitive)

    /// A message's words, with its web addresses picked out to be links.
    static func parts(_ text: String) -> [Part] {
        let ns = text as NSString
        var parts: [Part] = []
        var at = 0
        for match in address?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
            // The full stop or bracket after an address isn't part of it.
            var found = ns.substring(with: match.range)
            while let end = found.last, ".,;:!?'\")]".contains(end) { found.removeLast() }
            guard let url = URL(string: found), url.host?.isEmpty == false else { continue }
            if match.range.location > at {
                parts.append(Part(text: ns.substring(with: NSRange(location: at, length: match.range.location - at))))
            }
            parts.append(Part(text: found, url: url))
            at = match.range.location + (found as NSString).length
        }
        if at < ns.length { parts.append(Part(text: ns.substring(from: at))) }
        return parts
    }

    /// The book whose page on our website an address opens, or nil for any other address.
    static func linkedBook(_ url: URL) -> UUID? {
        guard url.host?.lowercased() == AppConfig.webURL.host else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count == 2, parts[0] == "books", parts[1].count == 36 else { return nil }
        return UUID(uuidString: parts[1])
    }

    struct SharedBook: Hashable {
        let id: UUID
        /// What's left to say beside the book's card.
        let words: String
    }

    /// The book a message shares, by the first link to one, and the words left beside its card: a
    /// link that starts or ends the message goes, one in the middle of a sentence stays.
    static func sharedBook(_ text: String) -> SharedBook? {
        let parts = Chat.parts(text)
        for (i, part) in parts.enumerated() {
            guard let id = part.url.flatMap(linkedBook) else { continue }
            func rest(_ some: ArraySlice<Part>) -> String { some.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines) }
            let before = rest(parts[..<i]), after = rest(parts[(i + 1)...])
            return SharedBook(id: id, words: before.isEmpty ? after : after.isEmpty ? before : text)
        }
        return nil
    }

    // MARK: Rows

    enum Row: Identifiable, Hashable {
        /// Above a stretch of talk.
        case time(String, label: String)
        /// `first` shows who is talking: the ones after it are the same person's.
        case message(ChatMessage, first: Bool)

        var id: String {
            switch self {
            case .time(let first, _): "time-\(first)"
            // Your own message keeps the id it was sent under, so the copy that said "Sending…"
            // becomes the real one in place.
            case .message(let m, _): (m.clientId ?? m.id).uuidString
            }
        }
    }

    /// What one person says within this long of their last message joins it.
    private static let run: TimeInterval = 10 * 60
    /// A quiet this long ends a stretch of talk: the next message gets a time above it.
    private static let quiet: TimeInterval = 60 * 60

    /// Messages, oldest first, with the time above each stretch of talk and one person's run joined up.
    static func rows(_ messages: [ChatMessage], zone: TimeZone = .current, now: Date = .now) -> [Row] {
        let times = messages.map { Timestamp.date($0.createdAt) ?? now }
        let days = times.map { DateFormatting.text($0, "yyyy-MM-dd", zone: zone) }
        func joins(_ i: Int, _ j: Int) -> Bool {
            guard i >= 0 else { return false }
            let (a, b) = (messages[i], messages[j])
            return !a.isEvent && !b.isEvent && a.author?.id == b.author?.id && days[i] == days[j]
                && times[j].timeIntervalSince(times[i]) < run
        }
        var rows: [Row] = []
        for (i, message) in messages.enumerated() {
            let sameDay = i > 0 && days[i - 1] == days[i]
            if !sameDay || times[i].timeIntervalSince(times[i - 1]) >= quiet {
                rows.append(.time((message.clientId ?? message.id).uuidString, label: stretchLabel(times[i], sameDay: sameDay, zone: zone, now: now)))
            }
            rows.append(.message(message, first: !joins(i - 1, i)))
        }
        return rows
    }

    /// "Today", "Yesterday", "Sunday" within the week, then the date.
    static func dayLabel(_ date: Date, zone: TimeZone = .current, now: Date = .now) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let ago = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if ago <= 0 { return "Today" }
        if ago == 1 { return "Yesterday" }
        if ago < 7 { return DateFormatting.text(date, "EEEE", zone: zone) }
        return DateFormatting.text(date, calendar.component(.year, from: date) == calendar.component(.year, from: now) ? "EEE, MMM d" : "MMM d, yyyy", zone: zone)
    }

    /// Above a stretch of talk: "Today 9:34 AM", and only "12:45 PM" for a later one the same day.
    static func stretchLabel(_ date: Date, sameDay: Bool, zone: TimeZone = .current, now: Date = .now) -> String {
        let time = DateFormatting.text(date, "h:mm a", zone: zone)
        if sameDay { return time }
        let day = dayLabel(date, zone: zone, now: now)
        return day.last?.isNumber == true ? "\(day), \(time)" : "\(day) \(time)"
    }

    /// "7:05 PM": when a message was sent, in its menu and beside it as you swipe the chat left.
    static func time(_ message: ChatMessage, zone: TimeZone = .current) -> String {
        Timestamp.date(message.createdAt).map { DateFormatting.text($0, "h:mm a", zone: zone) } ?? ""
    }

    /// Under a message, when there's something to add to it.
    static func foot(_ message: ChatMessage) -> String? {
        let notes: [String?] = [
            message.editedAt != nil ? "Edited" : nil,
            message.hidden && message.state == .open ? "Hidden from the club" : nil,
        ]
        return line(notes)
    }

    /// The parts there are, on one line; nil when there are none.
    private static func line(_ parts: [String?]) -> String? {
        let said = parts.compactMap { $0 }
        return said.isEmpty ? nil : said.joined(separator: " · ")
    }

    // MARK: Loading

    /// What an open chat holds: oldest first, and where the messages before them start.
    struct Loaded: Hashable {
        var messages: [ChatMessage] = []
        var next: MessagePage.Start?

        init() {}

        init(_ page: MessagePage) {
            messages = page.messages.reversed()
            next = page.next
        }

        /// The newest page, fetched again. It is the truth from its first message on, so what was
        /// edited, deleted or blocked since changes too; older messages already on screen stay.
        /// When it doesn't reach back to them, more came in than a page holds: start over from it.
        mutating func merge(latest page: MessagePage) {
            let fresh = Loaded(page)
            guard let from = page.next, let newest = messages.last, !Self.isEarlier(newest, than: from) else {
                self = fresh
                return
            }
            messages = messages.filter { Self.isEarlier($0, than: from) } + fresh.messages
        }

        /// The page before the oldest message on screen.
        mutating func merge(older page: MessagePage) {
            let known = Set(messages.map(\.id))
            messages = page.messages.reversed().filter { !known.contains($0.id) } + messages
            next = page.next
        }

        private static func isEarlier(_ m: ChatMessage, than start: MessagePage.Start) -> Bool {
            (m.createdAt, m.id.uuidString) < (start.before, start.beforeId.uuidString)
        }
    }
}

/// Navigation value for a chat, so any stack can push one and it comes back with the app's place.
enum ChatRoute: Hashable, Codable {
    case conversation(UUID)
    /// The messages with a friend, by their username: the first time, this is what starts them.
    case friend(String)
}
