import Foundation

/// "Help me pick": a reader puts two to four books from their library up for a vote and sends the
/// link; anyone who has it says which one to read next, with or without an account, on the website.
/// The app asks and shows how it's going. The database decides who may do what
/// (20270317000100_help_me_pick.sql). Mirrors src/domain/pick-vote.ts, whose test checks the words match.
struct PickVote: Decodable, Equatable {
    struct Book: Decodable, Equatable, Identifiable {
        let book: SpaceBook
        /// Nil until you may see the count; your own vote always says.
        let votes: Int?
        var id: UUID { book.id }

        enum CodingKeys: String, CodingKey { case votes }

        init(book: SpaceBook, votes: Int?) {
            self.book = book
            self.votes = votes
        }

        init(from decoder: Decoder) throws {
            book = try SpaceBook(from: decoder)
            let sent = try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Int.self, forKey: .votes)
            votes = sent.map { max(0, $0) }
        }
    }

    let code: String
    /// The reader who is asking.
    let name: String
    let closesAt: String
    let closed: Bool
    let total: Int
    let books: [Book]

    enum CodingKeys: String, CodingKey {
        case code, name, closed, total, books
        case closesAt = "closes_at"
    }

    // MARK: Words

    static let sizes = 2 ... 4
    /// How long a vote stays open.
    struct Length: Identifiable {
        let hours: Int
        let label: String
        var id: Int { hours }
    }
    static let lengths = [Length(hours: 24, label: "1 day"), Length(hours: 72, label: "3 days"), Length(hours: 168, label: "1 week")]
    static let defaultHours = 72

    static let title = "Help me pick"
    static let invite = "Can't decide what to read next? Send friends a link and let them vote. They don't need an account."
    /// What the link shows, said before it's made.
    static let note = "Anyone with the link sees your name, these books and, once they've voted, the count. You see how many votes each book gets, never who voted for what."

    enum Picture {
        static let note = "It carries the vote's address, so anyone who sees it can type it in. Your name isn't on it."
        static let alt = "The books up for your vote, with its address"
        static let fileName = "help-me-pick.png"
    }

    static func votesLabel(_ n: Int) -> String {
        n == 0 ? "No votes" : n == 1 ? "1 vote" : "\(n.formatted(.number.locale(Locale(identifier: "en_US")))) votes"
    }

    // MARK: This vote

    static func link(code: String) -> URL { AppConfig.webURL.appending(path: "pick/\(code)") }
    var link: URL { Self.link(code: code) }
    /// As it's printed on the picture: "bookworms.live/pick/k3m9x2ab".
    var address: String { "bookworms.live/pick/\(code)" }
    /// The heading friends see.
    var heading: String { "What should \(name) read next?" }

    /// The book or books ahead; none while nobody has voted.
    var leaders: [Book] {
        let most = books.map { $0.votes ?? 0 }.max() ?? 0
        return most > 0 ? books.filter { $0.votes == most } : []
    }

    /// How it went, or stands, in a line.
    var result: String {
        let ahead = leaders.map(\.book.title)
        guard let first = ahead.first else { return closed ? "Nobody voted this time" : "No votes yet" }
        if ahead.count > 1 { return closed ? "A tie: \(ahead.joined(separator: " and "))" : "It's a tie so far" }
        return closed ? "The pick: \(first)" : "\(first) is ahead"
    }

    /// Whether there's a picture to share: two books left to choose from, and votes once it's over.
    var hasPicture: Bool { books.count >= Self.sizes.lowerBound && !(closed && leaders.isEmpty) }

    func timeLeft(now: Date = Date()) -> String {
        guard let end = ISO8601.parse(closesAt) else { return "Voting has closed" }
        return Self.timeLeft(until: end, now: now)
    }

    /// "Closes in 3 days", to the nearest day or hour, so a fresh three-day vote says three.
    static func timeLeft(until end: Date, now: Date) -> String {
        let minutes = end.timeIntervalSince(now) / 60
        guard minutes > 0 else { return "Voting has closed" }
        if minutes < 60 { return "Closes in less than an hour" }
        let hours = Int((minutes / 60).rounded())
        if hours < 24 { return hours == 1 ? "Closes in 1 hour" : "Closes in \(hours) hours" }
        let days = Int((Double(hours) / 24).rounded())
        return days == 1 ? "Closes in 1 day" : "Closes in \(days) days"
    }

    // MARK: What can be put up

    /// Your own books, none private, the ones you want to read first, each group as the library
    /// has it. The art you chose for your copy is what friends see.
    static func pickable(_ entries: [ShelfEntry], privateCopies: Set<UUID>) -> [SpaceBook] {
        let shared = entries.filter { !privateCopies.contains($0.id) }
        let wanted = shared.filter { $0.status == "want_to_read" }
        let rest = shared.filter { $0.status != "want_to_read" }
        return (wanted + rest).map {
            SpaceBook(id: $0.book.id, title: $0.book.title, authors: $0.book.authors, coverUrl: $0.coverUrl)
        }
    }

    /// What a refusal from the database means, in words; nil when it isn't one of ours.
    static func problem(_ message: String) -> String? {
        problems.first { message.contains($0.key) }?.value
    }

    private static let problems: [String: String] = [
        "pick_vote_needs_two_to_four": "Pick two to four books.",
        "pick_vote_not_your_book": "One of those books isn't in your library anymore, or is private. Pick another.",
        "pick_vote_already_open": "You already have a vote open. End it before you start another.",
        "pick_vote_rate_limit": "That's a lot of votes for one day. Try again tomorrow.",
        "pick_vote_not_found": "This vote isn't here anymore.",
    ]
}
