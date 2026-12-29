import Foundation

// Reviews friends can answer: a finished, rated or reviewed book as one card, with the cheers
// on it and the replies under it. Mirrors the second half of src/domain/reviews.ts: keep the
// words and the rules in step.

/// One reader's finished, rated or reviewed copy, as review_feed, book_reviews and
/// review_thread return it.
struct ReviewCard: Identifiable, Hashable {
    /// The newest reply, for the one line under a card.
    struct LastReply: Decodable, Hashable {
        let authorId: UUID
        let authorName: String
        let body: String
        let createdAt: String

        enum CodingKeys: String, CodingKey {
            case body
            case authorId = "author_id"
            case authorName = "author_name"
            case createdAt = "created_at"
        }
    }

    /// The copy's id: what a cheer or a reply attaches to.
    let id: UUID
    let user: Person
    /// Wearing the reviewer's cover: it is their copy.
    let book: BookSummary
    let status: String
    /// 1 to 10, in half stars.
    var rating: Int? = nil
    var review: String? = nil
    var reviewHasSpoilers = false
    var moods: [String] = []
    var pace: String? = nil
    var finishedOn: String? = nil
    /// When it last belonged in Activity: the review, or the finish after it.
    let at: String
    /// A buddy's review, held back until you finish too: no stars, words or replies came with it.
    var waits = false
    /// How far you are in the same book while you read it with the spoiler shield on; nil otherwise.
    var myPercent: Double? = nil
    var cheers: [CheerRow] = []
    var replyCount = 0
    var lastReply: LastReply? = nil

    /// Whether there are words to show (an empty review counts as none).
    var hasWords: Bool { review?.isEmpty == false }

    /// The card as it shows once you give or take back a cheer, before the server answers.
    func cheered(_ cheer: Cheer, by me: UUID, given: Bool) -> ReviewCard {
        var card = self
        card.cheers.removeAll { $0.emoji == cheer.rawValue && $0.fromUser == me }
        if given { card.cheers.append(CheerRow(emoji: cheer.rawValue, fromUser: me)) }
        return card
    }
}

extension ReviewCard: Decodable {
    enum CodingKeys: String, CodingKey {
        case id, user, book, status, rating, review, moods, pace, at, waits, cheers
        case reviewHasSpoilers = "review_has_spoilers"
        case finishedOn = "finished_on"
        case myPercent = "my_percent"
        case replyCount = "reply_count"
        case lastReply = "last_reply"
    }

    /// Fails without its reader or its book: a card whose reader or book the caller can't see
    /// comes back without them, and `decodeList` drops it.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        user = try c.decode(Person.self, forKey: .user)
        book = try c.decode(BookSummary.self, forKey: .book)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "finished"
        rating = try c.decodeIfPresent(Int.self, forKey: .rating)
        review = try c.decodeIfPresent(String.self, forKey: .review)
        reviewHasSpoilers = try c.decodeIfPresent(Bool.self, forKey: .reviewHasSpoilers) ?? false
        moods = try c.decodeIfPresent([String].self, forKey: .moods) ?? []
        pace = try c.decodeIfPresent(String.self, forKey: .pace)
        finishedOn = try c.decodeIfPresent(String.self, forKey: .finishedOn)
        at = try c.decode(String.self, forKey: .at)
        waits = try c.decodeIfPresent(Bool.self, forKey: .waits) ?? false
        myPercent = try c.decodeIfPresent(Double.self, forKey: .myPercent)
        cheers = try c.decodeIfPresent([CheerRow].self, forKey: .cheers) ?? []
        replyCount = try c.decodeIfPresent(Int.self, forKey: .replyCount) ?? 0
        lastReply = try c.decodeIfPresent(LastReply.self, forKey: .lastReply)
    }

    /// Reads what the database handed back as cards, dropping anything that isn't one. Same as
    /// parseReviewCards on the website.
    static func decodeList(_ data: Data) -> [ReviewCard] {
        struct Lossy: Decodable {
            let value: ReviewCard?
            init(from decoder: Decoder) throws { value = try? ReviewCard(from: decoder) }
        }
        return ((try? JSONDecoder().decode([Lossy].self, from: data)) ?? []).compactMap(\.value)
    }
}

/// One answer under a review or under a shelf a friend shared.
struct ThreadReply: Decodable, Identifiable, Hashable {
    let id: UUID
    let author: Person
    let body: String
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id, author, body
        case createdAt = "created_at"
    }
}

typealias ReviewReply = ThreadReply

/// A review with every reply under it, oldest first.
struct ReviewThread: Hashable {
    var review: ReviewCard
    var replies: [ReviewReply]

    /// What review_thread returned, or nil when it returned nothing: the review is gone, or
    /// isn't the caller's to see. A reply whose writer can't be read is left out.
    static func decode(_ data: Data) -> ReviewThread? {
        struct Lossy: Decodable {
            let value: ReviewReply?
            init(from decoder: Decoder) throws { value = try? ReviewReply(from: decoder) }
        }
        struct Raw: Decodable {
            let review: ReviewCard
            let replies: [Lossy]?
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { return nil }
        return ReviewThread(review: raw.review, replies: (raw.replies ?? []).compactMap(\.value))
    }
}

/// Opens a review with its replies. `shown`: the reader already asked to see it past the
/// spoiler shield, on the row that led here.
struct ReviewRoute: Hashable, Codable {
    let id: UUID
    var shown = false
}

enum ReviewAnswers {
    /// The longest reply (the database checks the same).
    static let replyMax = 1000

    /// What a cheer or a reply is about: their words, their stars, or only that they finished.
    enum Part: String { case review, rating, finish }

    static func part(review: String?, rating: Int?) -> Part {
        review?.isEmpty == false ? .review : rating != nil ? .rating : .finish
    }

    /// "review", "rating" or "finish" from a notification, which names the part itself.
    static func partWord(_ part: String?) -> String {
        part == "rating" || part == "finish" ? part ?? "review" : "review"
    }

    /// Between the reader's name and the book's title in Activity: "finished" for a book they
    /// finished that week (the stars and words sit under it), "reviewed" or "rated" for an older
    /// one they came back to.
    static func verb(status: String, rating: Int?, review: String?, finishedOn: String?, at: String) -> String {
        if status == "did_not_finish" { return "didn't finish" }
        let finished = finishedOn.flatMap { DateFormatting.day.date(from: String($0.prefix(10))) }
        let shown = Timestamp.date(at)
        var fresh = false
        if let finished, let shown { fresh = abs(shown.timeIntervalSince(finished)) <= 8 * 86_400 }
        if status == "finished" && fresh { return "finished" }
        if review?.isEmpty == false { return "reviewed" }
        if rating != nil { return "rated" }
        return "finished"
    }

    static func verb(_ card: ReviewCard) -> String {
        verb(status: card.status, rating: card.rating, review: card.review, finishedOn: card.finishedOn, at: card.at)
    }

    /// The button under a review: "Reply" until somebody has, then how many did.
    static func replyLabel(_ count: Int) -> String {
        count <= 0 ? "Reply" : count == 1 ? "1 reply" : "\(count) replies"
    }

    /// Over a friend's review while you are partway through the same book. `percent` is already
    /// rounded down for display (Percent.text).
    static func shieldText(percent: String, firstName: String, hasWords: Bool) -> String {
        hasWords
            ? "You're \(percent) through this one. \(firstName)'s review and its replies wait until you finish."
            : "You're \(percent) through this one. The replies wait until you finish."
    }

    /// A buddy's review, kept back until you finish too.
    static func waitsText(firstName: String) -> String {
        "You're reading this together. What \(firstName) thought opens when you finish too."
    }

    /// What to say when a reply didn't go up, from the database's error.
    static func replyError(message: String?) -> String {
        let message = message ?? ""
        if message.contains("review_reply_rate_limit") { return "You've written a lot of replies today. Try again tomorrow." }
        if message.contains("review not found") { return "That review isn't there anymore." }
        if message.contains("review_replies_body_length") { return "Replies can be \(replyMax) characters at most." }
        return "Couldn't post your reply. Try again."
    }

    /// "Mysterious · hopeful · medium pace": the moods and the pace on one line, or nil with neither.
    static func tags(moods: [String], pace: String?) -> String? {
        var tags = moods
        if let pace { tags.append("\(pace) pace") }
        guard let first = tags.first else { return nil }
        // The website capitalizes the line's first letter the same way.
        tags[0] = first.prefix(1).uppercased() + String(first.dropFirst())
        return tags.joined(separator: " · ")
    }
}
