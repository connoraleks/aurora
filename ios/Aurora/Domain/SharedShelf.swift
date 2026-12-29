import Foundation

// Shelves worth sharing: a shelf's own page for whoever may open it, the cheers and replies on
// it, books friends suggest for it, and copies friends keep. Mirrors src/domain/shelves.ts:
// keep the words and the rules in step.

/// A shelf as shelf_page and shelf_feed return it.
struct SharedShelf: Identifiable, Hashable {
    /// Who a shelf shows to. `library`: the same people as its owner's library. `link`: anyone
    /// who has its address, with or without an account, as well.
    enum Visibility: String, CaseIterable, Identifiable {
        case library, `private`, link
        var id: String { rawValue }
    }

    /// Who is looking: the owner; someone who can see the owner's library; someone signed in
    /// who only has the link. (The website's fourth, a guest without an account, never signs in here.)
    enum Viewer: String { case owner, friend, link, guest }

    /// One book of a shelf.
    struct Book: Decodable, Identifiable, Hashable {
        /// Where the book stands in your own library.
        struct Mine: Decodable, Hashable {
            let status: String
            var percent: Double = 0

            enum CodingKeys: String, CodingKey { case status, percent }

            init(status: String, percent: Double = 0) {
                self.status = status
                self.percent = percent
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                status = try c.decode(String.self, forKey: .status)
                percent = try c.decodeIfPresent(Double.self, forKey: .percent) ?? 0
            }
        }

        /// The owner's copy, for the owner alone: what a note or a new order is saved against.
        let entryId: UUID?
        let book: BookSummary
        var note: String?
        let suggestedBy: Person?
        /// Your own copy of the same book (any edition); nil when it isn't in your library.
        var mine: Mine?

        /// The owner's copy on your own shelf, the book anywhere else.
        var id: UUID { entryId ?? book.id }

        enum CodingKeys: String, CodingKey {
            case book, note, mine
            case entryId = "entry_id"
            case suggestedBy = "suggested_by"
        }

        init(entryId: UUID? = nil, book: BookSummary, note: String? = nil, suggestedBy: Person? = nil, mine: Mine? = nil) {
            self.entryId = entryId
            self.book = book
            self.note = note
            self.suggestedBy = suggestedBy
            self.mine = mine
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            entryId = try c.decodeIfPresent(UUID.self, forKey: .entryId)
            book = try c.decode(BookSummary.self, forKey: .book)
            note = try c.decodeIfPresent(String.self, forKey: .note)
            // Somebody whose profile can't be read is left out, not a reason to drop the book.
            suggestedBy = try? c.decodeIfPresent(Person.self, forKey: .suggestedBy)
            mine = try? c.decodeIfPresent(Mine.self, forKey: .mine)
        }
    }

    /// A book a friend thinks belongs on the shelf: to its owner every one that waits, to a
    /// friend their own.
    struct Suggestion: Decodable, Identifiable, Hashable {
        let id: UUID
        let from: Person?
        let book: BookSummary
        let note: String?
        let createdAt: String

        enum CodingKeys: String, CodingKey {
            case id, from, book, note
            case createdAt = "created_at"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            from = try? c.decodeIfPresent(Person.self, forKey: .from)
            book = try c.decode(BookSummary.self, forKey: .book)
            note = try c.decodeIfPresent(String.self, forKey: .note)
            createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        }
    }

    /// On a copy: whose shelf it was made from, and which while that one can still be opened.
    struct CopiedFrom: Decodable, Hashable {
        struct Source: Decodable, Hashable {
            let id: UUID
            let name: String
        }

        let owner: Person?
        let shelf: Source?

        enum CodingKeys: String, CodingKey { case owner, shelf }

        init(owner: Person?, shelf: Source?) {
            self.owner = owner
            self.shelf = shelf
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            owner = try? c.decodeIfPresent(Person.self, forKey: .owner)
            shelf = try? c.decodeIfPresent(Source.self, forKey: .shelf)
        }
    }

    /// The owner alone: how many friends saved a copy, and who did last.
    struct Copies: Decodable, Hashable {
        var count = 0
        var latestName: String?

        enum CodingKeys: String, CodingKey {
            case count
            case latestName = "latest_name"
        }

        init(count: Int = 0, latestName: String? = nil) {
            self.count = count
            self.latestName = latestName
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
            latestName = try c.decodeIfPresent(String.self, forKey: .latestName)
        }
    }

    let id: UUID
    var name: String
    var description: String?
    var numbered = false
    var visibility = Visibility.library
    /// When it was posted to Activity; never told to someone who only has the link.
    var sharedAt: String?
    let owner: Person
    var count = 0
    /// How many you've read, and how many aren't in your library; nil on your own shelf.
    var myRead: Int?
    var missing: Int?
    /// All of them on the shelf's page; the first five in Activity.
    var books: [Book] = []
    var copiedFrom: CopiedFrom?
    var viewer = Viewer.friend
    var cheers: [CheerRow] = []
    var replyCount = 0
    var lastReply: ReviewCard.LastReply?
    /// The page alone: the thread, whether you may add to it, and suggestions waiting.
    var replies: [ThreadReply] = []
    var canAnswer = false
    var suggestions: [Suggestion] = []
    var copies: Copies?

    /// The shelf as it shows once you give or take back a cheer, before the server answers.
    func cheered(_ cheer: Cheer, by me: UUID, given: Bool) -> SharedShelf {
        var shelf = self
        shelf.cheers.removeAll { $0.emoji == cheer.rawValue && $0.fromUser == me }
        if given { shelf.cheers.append(CheerRow(emoji: cheer.rawValue, fromUser: me)) }
        return shelf
    }
}

extension SharedShelf: Decodable {
    enum CodingKeys: String, CodingKey {
        case id, name, description, numbered, visibility, owner, count, missing, books, viewer, cheers, replies, suggestions, copies
        case sharedAt = "shared_at"
        case myRead = "my_read"
        case copiedFrom = "copied_from"
        case replyCount = "reply_count"
        case lastReply = "last_reply"
        case canAnswer = "can_answer"
    }

    /// Reads a list leaving out what can't be read: a book that is gone, a reply whose writer
    /// can't be seen.
    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    /// Fails without its owner or for somebody the page isn't for, as parseSharedShelf does.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        numbered = try c.decodeIfPresent(Bool.self, forKey: .numbered) ?? false
        visibility = Visibility(rawValue: try c.decodeIfPresent(String.self, forKey: .visibility) ?? "") ?? .library
        sharedAt = try c.decodeIfPresent(String.self, forKey: .sharedAt)
        owner = try c.decode(Person.self, forKey: .owner)
        let listed = (try c.decodeIfPresent([Lossy<Book>].self, forKey: .books) ?? []).compactMap(\.value)
        books = listed
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? listed.count
        myRead = try c.decodeIfPresent(Int.self, forKey: .myRead)
        missing = try c.decodeIfPresent(Int.self, forKey: .missing)
        copiedFrom = try? c.decodeIfPresent(CopiedFrom.self, forKey: .copiedFrom)
        guard let who = Viewer(rawValue: try c.decode(String.self, forKey: .viewer)) else {
            throw DecodingError.dataCorruptedError(forKey: .viewer, in: c, debugDescription: "Unknown viewer")
        }
        viewer = who
        cheers = try c.decodeIfPresent([CheerRow].self, forKey: .cheers) ?? []
        replyCount = try c.decodeIfPresent(Int.self, forKey: .replyCount) ?? 0
        lastReply = try? c.decodeIfPresent(ReviewCard.LastReply.self, forKey: .lastReply)
        replies = (try c.decodeIfPresent([Lossy<ThreadReply>].self, forKey: .replies) ?? []).compactMap(\.value)
        canAnswer = try c.decodeIfPresent(Bool.self, forKey: .canAnswer) ?? false
        suggestions = (try c.decodeIfPresent([Lossy<Suggestion>].self, forKey: .suggestions) ?? []).compactMap(\.value)
        copies = try? c.decodeIfPresent(Copies.self, forKey: .copies)
    }

    /// What shelf_page returned, or nil when it returned nothing: the shelf is gone, or isn't
    /// the caller's to open.
    static func decode(_ data: Data) -> SharedShelf? {
        try? JSONDecoder().decode(SharedShelf.self, from: data)
    }

    /// Reads what shelf_feed handed back, dropping anything that isn't a shelf. Same as
    /// parseSharedShelves on the website.
    static func decodeList(_ data: Data) -> [SharedShelf] {
        ((try? JSONDecoder().decode([Lossy<SharedShelf>].self, from: data)) ?? []).compactMap(\.value)
    }
}

/// Opens a shelf's own page. `replies`: scroll to the replies (a reply's notification,
/// Activity's reply button).
struct ShelfRoute: Hashable, Codable {
    let id: UUID
    var replies = false
}

enum ShelfWords {
    /// The longest reply under a shelf, note on a book, and reason for a suggestion (the database checks the same).
    static let replyMax = 1000
    static let noteMax = 280
    /// Books shown before "Show all" on a shelf's page.
    static let booksShown = 8
    /// Covers in a shared shelf's row in Activity (the database sends this many books).
    static let feedCovers = 5

    /// A shelf's own address, the same on the website, in the app and in a link sent anywhere.
    static func path(_ id: UUID) -> String { "/shelves/\(id.uuidString.lowercased())" }

    /// The address to send or copy.
    static func url(_ id: UUID) -> URL { AppConfig.webURL.appending(path: "shelves/\(id.uuidString.lowercased())") }

    /// The shelf an address opens, or nil for any other address.
    static func id(fromPath path: String) -> UUID? {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count == 2, parts[0] == "shelves", parts[1].count == 36 else { return nil }
        return UUID(uuidString: parts[1])
    }

    /// Under the title: "12 books · numbered".
    static func facts(count: Int, numbered: Bool) -> String {
        [Words.counted(count, "book"), numbered ? "numbered" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    /// "You've read 7 of 12", for someone else's shelf; nil on your own or with nothing on it.
    static func progressText(count: Int, myRead: Int?) -> String? {
        guard let myRead, count > 0 else { return nil }
        if myRead >= count { return count == 1 ? "You've read it" : "You've read all \(Words.formatCount(count))" }
        return "You've read \(Words.formatCount(myRead)) of \(Words.formatCount(count))"
    }

    /// In Activity, under the covers: "12 books · you've read 7".
    static func feedFacts(count: Int, myRead: Int?) -> String {
        var read: String?
        if let myRead, myRead > 0 { read = myRead >= count ? "you've read them all" : "you've read \(Words.formatCount(myRead))" }
        return [Words.counted(count, "book"), read].compactMap { $0 }.joined(separator: " · ")
    }

    /// "+7" after the covers in Activity; nil when every book is showing.
    static func moreCovers(count: Int, shown: Int) -> String? {
        let more = count - shown
        return more > 0 ? "+\(Words.formatCount(more))" : nil
    }

    /// "Add 4 to Want to read"; nil when there's nothing to add (or it's yours).
    static func addMissingLabel(_ missing: Int?) -> String? {
        guard let missing, missing > 0 else { return nil }
        return missing == 1 ? "Add 1 to Want to read" : "Add \(Words.formatCount(missing)) to Want to read"
    }

    /// After the tap: what went onto Want to read.
    static func addedMissingText(_ added: Int) -> String {
        if added <= 0 { return "They're all in your library already." }
        return added == 1 ? "Added 1 book to Want to read." : "Added \(Words.formatCount(added)) books to Want to read."
    }

    /// Beside a book on somebody else's shelf: where it stands in your own library; nil = "Add".
    static func mark(_ mine: SharedShelf.Book.Mine?) -> String? {
        guard let mine else { return nil }
        switch mine.status {
        case "finished": return "Read"
        case "reading": return "Reading, \(Percent.text(mine.percent))"
        case "did_not_finish": return "Set aside"
        default: return "On your list"
        }
    }

    /// The pill in the Sharing card, and the three choices behind it.
    static func visibilityLabel(_ v: SharedShelf.Visibility) -> (label: String, hint: String) {
        switch v {
        case .library: return (label: "Same as my library", hint: "Whoever can see your library can open this shelf.")
        case .private: return (label: "Only me", hint: "Nobody else can open it, and it can't be shared.")
        case .link: return (label: "Anyone with the link", hint: "It also opens without an account: its name, your notes and the books. Never a private book.")
        }
    }

    /// Under "Who can see it", for the choice made.
    static func visibilityLine(_ v: SharedShelf.Visibility) -> String {
        switch v {
        case .library: "Starts the same as your library."
        case .private: "Nobody else can open it."
        case .link: "Opens without an account too. Never a private book."
        }
    }

    /// What the pill says for "the same as my library": who that is, from Settings > Privacy
    /// (`shelf_visibility` there: everyone, friends and clubmates, friends, only me).
    static func libraryAudience(_ setting: String?) -> String {
        switch setting ?? "" {
        case "everyone": "Everyone on Book Worms"
        case "friends": "Friends"
        case "only_me": "Only me"
        default: "Friends and clubmates"
        }
    }

    /// Nobody else can open it: its own setting, or a library kept to yourself.
    static func closed(_ v: SharedShelf.Visibility, librarySetting: String?) -> Bool {
        v == .private || (v == .library && librarySetting == "only_me")
    }

    /// In place of the share buttons on a shelf nobody else can open.
    static func closedNote(_ v: SharedShelf.Visibility) -> String {
        v == .private
            ? "Only you can open this shelf, so there is nothing to share yet."
            : "Your library is set to Only me, so this shelf is too. Pick \u{201C}Anyone with the link\u{201D} to share it anyway."
    }

    /// The line under the share buttons once a shelf is shared: "Shared Dec 27. 4 cheers, 2
    /// replies, and Maya saved a copy." `day` is already the reader's own day, "Dec 27".
    static func sharedStatusText(day: String?, cheers: Int, replies: Int, copies: SharedShelf.Copies?) -> String? {
        guard let day else { return nil }
        let n = copies?.count ?? 0
        let saved: String? = n <= 0 ? nil : n == 1 ? "\(Words.firstName(copies?.latestName ?? "A friend")) saved a copy" : "\(Words.formatCount(n)) friends saved a copy"
        let parts = [cheers > 0 ? Words.counted(cheers, "cheer") : nil, replies > 0 ? Words.counted(replies, "reply", "replies") : nil, saved].compactMap { $0 }
        let tail: String
        switch parts.count {
        case 0: tail = ""
        case 1: tail = " \(sentence(parts[0]))."
        default: tail = " \(sentence("\(parts.dropLast().joined(separator: ", ")), and \(parts[parts.count - 1])"))."
        }
        return "Shared \(day).\(tail)"
    }

    private static func sentence(_ text: String) -> String { text.prefix(1).uppercased() + String(text.dropFirst()) }

    /// "Dec 27", in the reader's own time zone.
    static func day(_ iso: String?) -> String? {
        guard let iso, let date = Timestamp.date(iso) else { return nil }
        return date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: "en_US")))
    }

    /// Under a copy's title: "Saved from Priya's shelf".
    static func copiedFromText(_ from: SharedShelf.CopiedFrom) -> String {
        from.owner.map { "Saved from \(Words.firstName($0.displayName))'s shelf" } ?? "Saved from a friend's shelf"
    }

    /// The message a shelf goes to one friend with; the link opens the shelf in the app.
    static func message(name: String, url: String) -> String { "My shelf \"\(name)\": \(url)" }

    /// What to say when a shelf wouldn't share, from the database's error.
    static func shareError(message: String?) -> String {
        let message = message ?? ""
        if message.contains("shelf_empty") { return "Put a book on the shelf first. A private book doesn't count." }
        if message.contains("shelf_private") { return "A shelf only you can see can't be shared. Change who can see it first." }
        return "Couldn't share the shelf. Try again."
    }

    /// What to say when a reply under a shelf didn't go up.
    static func replyError(message: String?) -> String {
        let message = message ?? ""
        if message.contains("shelf_reply_rate_limit") { return "You've written a lot of replies today. Try again tomorrow." }
        if message.contains("shelf not found") { return "That shelf isn't there anymore." }
        if message.contains("shelf_replies_body_length") { return "Replies can be \(Words.formatCount(replyMax)) characters at most." }
        return "Couldn't post your reply. Try again."
    }

    /// What to say when a suggestion didn't go through.
    static func suggestionError(message: String?, ownerFirstName: String) -> String {
        let message = message ?? ""
        if message.contains("shelf_suggestions_once") { return "You've suggested that one already. \(ownerFirstName) decides whether it goes on." }
        if message.contains("shelf_suggestion_on_shelf") { return "That book is on the shelf already." }
        if message.contains("shelf_suggestion_rate_limit") { return "You've made a lot of suggestions today. Try again tomorrow." }
        if message.contains("shelf_suggestion_full") { return "\(ownerFirstName) has a lot of suggestions to look at. Try again later." }
        if message.contains("shelf_suggestions_note") { return "Keep the reason under \(noteMax) characters." }
        if message.contains("shelf not found") { return "That shelf isn't there anymore." }
        return "Couldn't send your suggestion. Try again."
    }

    /// What to say when a copy couldn't be saved.
    static func copyError(message: String?) -> String {
        let message = message ?? ""
        if message.contains("up to 100") { return "You can have up to 100 shelves. Delete one to save a copy." }
        if message.contains("shelf_copy_name") { return "Rename one of your copies of this shelf first." }
        return "Couldn't save a copy. Try again."
    }

    /// Under the replies when there are none yet.
    static func emptyReplies(mine: Bool, canAnswer: Bool, ownerFirstName: String) -> String {
        if mine { return "Nothing yet. Friends who open your shelf can answer here." }
        return canAnswer ? "Be the first to tell \(ownerFirstName) what you think." : "Nothing yet."
    }

    /// The rows of a book's Move menu that can do something from its place: none of them for
    /// the only book, no "up" for the first, no "down" for the last.
    static func moves(from index: Int, count: Int) -> (up: Bool, down: Bool) {
        (up: index > 0 && count > 1, down: index < count - 1 && count > 1)
    }

    /// A list with the book at `from` moved to `to`; unchanged when either is out of range.
    static func moved<T>(_ items: [T], from: Int, to: Int) -> [T] {
        guard from != to, items.indices.contains(from), items.indices.contains(to) else { return items }
        var next = items
        let item = next.remove(at: from)
        next.insert(item, at: to)
        return next
    }
}
