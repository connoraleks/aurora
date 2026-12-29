import Foundation

/// One row of `notifications`, and how it reads. Mirrors src/domain/notifications.ts:
/// keep the wording, links and defaults in step.
struct AppNotification: Codable, Identifiable, Hashable {
    let id: UUID
    let kind: String
    let clubId: UUID?
    /// What it's about: for a buddy read's kinds, the buddy read.
    var subjectId: UUID?
    let data: Payload
    let createdAt: String
    let updatedAt: String
    let readAt: String?

    var unread: Bool { readAt == nil }

    struct Payload: Codable, Hashable {
        var actorName: String?
        var actorIds: [String]?
        var count: Int?
        var username: String?
        var clubName: String?
        var bookTitle: String?
        var bookId: UUID?
        var clubBookId: UUID?
        var commentId: UUID?
        var snippet: String?
        var meetingId: UUID?
        var title: String?
        var startsAt: String?
        var timezone: String?
        var location: String?
        var roundTitle: String?
        var nominationsPerMember: Int?
        /// An admin went back from voting to nominations.
        var reopened: Bool?
        /// A removed nomination: whether another book can go in ("nominating") or not.
        var roundStatus: String?
        var question: String?
        var status: String?
        var fromVote: Bool?
        var emoji: String?
        var reason: String?
        var subjectType: String?
        /// Feedback: "web" or "ios".
        var platform: String?
        var source: String?
        /// Cheers on an achievement carry its key instead of a book.
        var achievementKey: String?
        /// Duels: what decides it, how long, and how it ended for the person being told.
        var metric: String?
        var lengthDays: Int?
        var result: String?
        /// Club quests.
        var questKind: String?
        var target: Int?
        var month: String?
        /// Club goals: "set" or "reached", the year, and "books" or "pages".
        var goalEvent: String?
        var year: Int?
        var goalKind: String?
        /// Guestbook: the page's owner (the person told), for the link.
        var profileUsername: String?
        /// A note at a spot: where in the book it opens.
        var percent: Double?
        /// A buddy read's week: what it covers, which week of how many, and its last day.
        var label: String?
        var week: Int?
        var weeks: Int?
        var endsOn: String?
        /// A book to finish by a date: the day, what that takes a day now, and false when the
        /// book isn't started.
        var started: Bool?
        var finishBy: String?
        var perDay: Int?
        var perDayUnit: String?
        /// A paper book on loan: the day it goes back, and who is next once it's home.
        var dueOn: String?
        var nextName: String?
        /// A clubmate's book to read offline: for how long.
        var days: Int?
        /// A cheer or a reply on a finished, rated or reviewed book: the copy, which part
        /// ("review", "rating" or "finish"), and whose it is.
        var userBookId: UUID?
        var part: String?
        var reviewerId: String?
        var reviewerName: String?
        /// A reply: true for the reviewer (or the shelf's owner), false for somebody else who
        /// wrote in the thread.
        var yours: Bool?
        /// A cheer, a reply, a suggestion or a saved copy of a shelf: which shelf, and whose it is.
        var collectionId: UUID?
        var shelfName: String?
        var ownerId: String?
        var ownerName: String?
        /// A suggestion the owner added: its place, on a numbered shelf.
        var number: Int?

        enum CodingKeys: String, CodingKey {
            case actorName = "actor_name", actorIds = "actor_ids", count, username
            case clubName = "club_name", bookTitle = "book_title", bookId = "book_id", clubBookId = "club_book_id"
            case commentId = "comment_id", snippet, meetingId = "meeting_id", title
            case startsAt = "starts_at", timezone, location, roundTitle = "round_title"
            case nominationsPerMember = "nominations_per_member", reopened, roundStatus = "round_status", question, status
            case fromVote = "from_vote", emoji, achievementKey = "achievement_key"
            case reason, subjectType = "subject_type", platform, source
            case metric, lengthDays = "length_days", result
            case questKind = "quest_kind", target, month
            case goalEvent = "goal_event", year, goalKind = "goal_kind"
            case profileUsername = "profile_username"
            case percent
            case label, week, weeks, endsOn = "ends_on"
            case dueOn = "due_on", nextName = "next_name", days
            case finishBy = "finish_by", perDay = "per_day", perDayUnit = "per_day_unit", started
            case userBookId = "user_book_id", part, reviewerId = "reviewer_id", reviewerName = "reviewer_name", yours
            case collectionId = "collection_id", shelfName = "shelf_name", ownerId = "owner_id", ownerName = "owner_name", number
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, data
        case clubId = "club_id"
        case subjectId = "subject_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case readAt = "read_at"
    }

    // MARK: Words

    struct Text: Hashable {
        let title: String
        let body: String?
    }

    func text(filterProfanity: Bool = true) -> Text {
        let d = data
        let actor = d.actorName ?? "Someone"
        let club = d.clubName ?? "your club"
        let book = d.bookTitle ?? "the book"
        let count = d.count ?? 1
        let people = max(1, d.actorIds?.count ?? 1)
        let snippet = d.snippet.map { DiscussionCopy.display($0, filter: filterProfanity) }
        let shelf = d.shelfName.map { DiscussionCopy.display($0, filter: filterProfanity) } ?? "a shelf"
        func others(_ n: Int) -> String { n == 1 ? "1 other" : "\(n) others" }
        let due = d.dueOn.map { FinishPlan.date(String($0.prefix(10)), today: String($0.prefix(10))) }

        switch kind {
        case "friend_request":
            return Text(title: "\(actor) sent you a friend request", body: nil)
        case "friend_accepted":
            return Text(title: "\(actor) accepted your friend request", body: nil)
        case "guestbook":
            if people > 1 { return Text(title: "\(actor) and \(others(people - 1)) signed your guestbook", body: nil) }
            return Text(title: count <= 1 ? "\(actor) signed your guestbook" : "\(actor) left \(count) notes in your guestbook",
                        body: count <= 1 ? snippet : nil)
        case "recommendation":
            return Text(title: "\(actor) thinks you'd like \(book)", body: snippet)
        case "recommendation_added":
            return Text(title: "\(actor) added \(book) to their library", body: "You recommended it.")
        case "spot_note":
            return Text(title: "\(actor) left you a note in \(book)",
                        body: d.percent.map { "It opens when you reach \(Percent.reach($0))%." } ?? "It opens when you get there.")
        case "spot_note_reached":
            return Text(title: "You reached \(actor)'s note in \(book)", body: snippet)
        case "buddy_invite":
            return Text(title: "\(actor) invited you to buddy read \(book)", body: "Join to see each other's progress.")
        case "buddy_joined":
            return Text(title: people <= 1 ? "\(actor) joined your buddy read of \(book)" : "\(actor) and \(others(people - 1)) joined your buddy read of \(book)", body: nil)
        case "buddy_week":
            let which = d.week.flatMap { w in d.weeks.map { "Week \(w) of \($0)" } } ?? "A new week"
            let by = d.endsOn.flatMap(Self.weekdayMonthDay).map { "by \($0)" }
            let body = [d.label, by].compactMap { $0 }.joined(separator: ", ")
            return Text(title: "\(which) starts in your buddy read of \(book)", body: body.isEmpty ? nil : body + ".")
        case "finish_behind":
            let by = d.finishBy.map { FinishPlan.date(String($0.prefix(10)), today: String($0.prefix(10))) }
            let unit = d.perDayUnit.flatMap(FinishPlan.Unit.init(rawValue:)) ?? .pages
            // "Behind" is wrong for a book that isn't started (a date on a Want to read book).
            return Text(title: d.started == false ? "Time to start \(book)" : "You're a little behind in \(book)",
                        body: d.perDay.flatMap { n in by.map { "\(FinishPlan.amount(n, unit)) a day gets you there by \($0)." } })
        case "loan_request":
            return Text(title: "\(actor) would like to borrow \(book)", body: snippet.map { "“\($0)”" } ?? "Say yes when you're ready to hand it over.")
        case "loan_lent":
            return Text(title: "\(actor) is lending you \(book)", body: due.map { "It goes back by \($0)." } ?? "There's no return date.")
        case "loan_asked_back":
            return Text(title: "\(actor) would like \(book) back", body: snippet.map { "“\($0)”" } ?? "Give it back when you next see each other.")
        case "loan_due":
            return Text(title: "\(book) goes back to \(actor) soon", body: due.map { "By \($0). Still reading? You can keep it two more weeks." })
        case "loan_past_due":
            return Text(title: "\(actor) still has \(book)", body: due.map { "It was due back \($0)." })
        case "loan_more_time":
            return Text(title: "\(actor) is keeping \(book) a little longer", body: due.map { "Now due back \($0). You can still ask for it back." })
        case "loan_returned":
            return Text(title: "\(actor) gave \(book) back", body: d.nextName.map { "\($0) is next on the waitlist." })
        case "file_request":
            return Text(title: "\(actor) asks to borrow \(book) for \(BookLending.daysText(d.days ?? 1))", body: "To read offline. You may not be able to open it until they're done.")
        case "file_lent":
            return Text(title: "\(actor) lent you \(book) for \(BookLending.daysText(d.days ?? 1))", body: "Save it in the iPhone app to read offline.")
        case "file_asked_back":
            return Text(title: "\(actor) would like \(book) back", body: "It leaves your phone the next time you open Book Worms.")
        case "club_invite":
            return Text(title: "\(actor) invited you to join \(club)", body: "Accept or decline in Social.")
        case "club_owner":
            // No name when it came from someone who deleted their account. Tapping opens the club.
            return Text(title: d.actorName == nil ? "You're now the owner of \(club)" : "\(actor) made you the owner of \(club)",
                        body: "You can choose its admins and change anything in Club settings.")
        // Messages wait in Social, under Messages, never in the bell's list; a push says these.
        case "message", "club_message", "message_reply":
            return Text(title: kind == "message" ? actor : kind == "message_reply" ? "\(actor) replied to you in \(club)" : "\(actor) in \(club)",
                        body: snippet ?? "Sent a message about a book")
        case "reply":
            return Text(title: "\(actor) replied to you about \(book)", body: snippet)
        case "discussion":
            let title = count <= 1 ? "\(actor) posted about \(book)"
                : people == 1 ? "\(actor) posted \(count) times about \(book)"
                : "\(actor) and \(others(people - 1)) posted about \(book)"
            return Text(title: title, body: snippet.map { "\(club): \($0)" } ?? club)
        case "meeting_new", "meeting_changed", "meeting_reminder":
            let name = d.title ?? "Meeting"
            let title = kind == "meeting_new" ? "New meeting in \(club): \(name)"
                : kind == "meeting_changed" ? "\(name) has changed" : "Coming up: \(name)"
            let when = meetingWhen.map { $0 + (d.location.map { " · \($0)" } ?? "") }
            return Text(title: title, body: when ?? club)
        case "meeting_cancelled":
            return Text(title: "\(d.title ?? "A meeting") was canceled", body: meetingWhen.map { "\(club) · was \($0)" } ?? club)
        case "round_nominating":
            let per = d.nominationsPerMember.map { ": suggest up to \($0) book\($0 == 1 ? "" : "s")" } ?? ""
            return Text(title: "Nominations are open\(d.reopened == true ? " again" : "") in \(club)", body: (d.roundTitle ?? "Next book") + per)
        case "round_voting":
            return Text(title: "Voting is open in \(club)", body: d.roundTitle)
        case "nomination_removed":
            return Text(title: "\(actor) removed \(book) from the vote in \(club)",
                        body: d.roundStatus == "nominating" ? "You can nominate another book." : d.roundTitle)
        case "poll":
            return Text(title: "\(actor) started a poll in \(club)", body: d.question.map { DiscussionCopy.display($0, filter: filterProfanity) })
        case "club_read":
            let title = d.fromVote == true ? "\(book) won the vote in \(club)"
                : d.status == "current" ? "\(club) is now reading \(book)" : "\(club) added \(book) to its reading list"
            let by = d.finishBy.map { FinishPlan.date(String($0.prefix(10)), today: String($0.prefix(10))) }
            return Text(title: title, body: d.status == "current" ? by.map { "Finish by \($0)" } : nil)
        case "member_joined":
            return Text(title: people <= 1 ? "\(actor) joined \(club)" : "\(actor) and \(others(people - 1)) joined \(club)", body: nil)
        case "review_reply":
            let names = people <= 1 ? actor : "\(actor) and \(others(people - 1))"
            let what = "\(ReviewAnswers.partWord(d.part)) of \(book)"
            // The reviewer is told about "your review"; somebody else who wrote in the thread
            // hears whose it is.
            let byReviewer = people <= 1 && d.reviewerId != nil && d.actorIds?.first?.lowercased() == d.reviewerId?.lowercased()
            let title: String
            if d.yours != false {
                title = "\(names) replied to your \(what)"
            } else if byReviewer {
                title = "\(actor) replied on their \(what)"
            } else {
                title = "\(names) also replied to \(d.reviewerName ?? "a friend")'s \(what)"
            }
            return Text(title: title, body: count <= 1 ? snippet : nil)
        case "shelf_reply":
            let names = people <= 1 ? actor : "\(actor) and \(others(people - 1))"
            // The owner is told about "your shelf"; somebody else who wrote in the thread hears
            // whose it is.
            let byOwner = people <= 1 && d.ownerId != nil && d.actorIds?.first?.lowercased() == d.ownerId?.lowercased()
            let title: String
            if d.yours != false {
                title = "\(names) replied on your shelf \(shelf)"
            } else if byOwner {
                title = "\(actor) replied on their shelf \(shelf)"
            } else {
                title = "\(names) also replied on \(d.ownerName ?? "a friend")'s shelf \(shelf)"
            }
            return Text(title: title, body: count <= 1 ? snippet : nil)
        case "shelf_suggestion":
            let title = people > 1 ? "\(actor) and \(others(people - 1)) suggested books for your shelf \(shelf)"
                : count <= 1 ? "\(actor) suggested a book for your shelf \(shelf)" : "\(actor) suggested \(count) books for your shelf \(shelf)"
            // The book, then why it belongs: "The Goblin Emperor. All kindness and court gossip."
            var body: String?
            if count <= 1, let bookTitle = d.bookTitle {
                body = [bookTitle, snippet].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ". ")
            }
            return Text(title: title, body: body)
        case "shelf_suggestion_added":
            var body: String?
            if let bookTitle = d.bookTitle {
                if let number = d.number, number > 0 {
                    body = "\(bookTitle) is number \(number)."
                } else {
                    body = "\(bookTitle) is on the shelf now."
                }
            }
            return Text(title: "\(actor) added your suggestion to \(shelf)", body: body)
        case "shelf_copied":
            return Text(
                title: people <= 1 ? "\(actor) saved a copy of your shelf \(shelf)" : "\(actor) and \(others(people - 1)) saved a copy of your shelf \(shelf)",
                body: nil
            )
        case "friend_review":
            return Text(title: count <= 1 ? "\(actor) reviewed \(book)" : "\(actor) reviewed \(count) books", body: nil)
        case "cheer":
            let emoji = ["clap": "👏 ", "fire": "🔥 ", "party": "🎉 "][d.emoji ?? ""] ?? ""
            if d.userBookId != nil {
                let what = "\(ReviewAnswers.partWord(d.part)) of \(book)"
                return Text(title: people <= 1 ? "\(emoji)\(actor) cheered your \(what)" : "\(emoji)\(actor) and \(others(people - 1)) cheered your \(what)", body: nil)
            }
            if d.collectionId != nil {
                return Text(title: people <= 1 ? "\(emoji)\(actor) cheered your shelf \(shelf)" : "\(emoji)\(actor) and \(others(people - 1)) cheered your shelf \(shelf)", body: nil)
            }
            if let key = d.achievementKey {
                let name = Achievements.copy(for: key).name
                return Text(
                    title: people <= 1 ? "\(emoji)\(actor) cheered your \(name) stamp" : "\(emoji)\(actor) and \(others(people - 1)) cheered your \(name) stamp",
                    body: nil
                )
            }
            return Text(
                title: people <= 1 ? "\(emoji)\(actor) cheered your reading" : "\(emoji)\(actor) and \(others(people - 1)) cheered your reading",
                body: d.bookTitle
            )
        case "duel_challenge", "duel_accepted":
            let what = Competition.duelTitle(metric: DuelMetric(rawValue: d.metric ?? "") ?? .pages, lengthDays: d.lengthDays ?? 7, bookTitle: d.bookTitle)
            return kind == "duel_challenge"
                ? Text(title: "\(actor) challenged you to a duel", body: "\(what). Accept or decline in Social.")
                : Text(title: "\(actor) accepted your duel", body: "\(what). It starts now.")
        case "duel_result":
            let title = d.result == "won" ? "You won your duel with \(actor)"
                : d.result == "draw" ? "Your duel with \(actor) ended in a draw" : "Your duel with \(actor) is over"
            return Text(title: title, body: d.result == "lost" ? "\(actor) took this one. Rematch?" : nil)
        case "club_goal":
            let year = d.year ?? Calendar.current.component(.year, from: Date())
            let goal = ClubGoal.title(.init(kind: d.goalKind ?? "books", target: d.target ?? 0, progress: 0, year: year))
            return d.goalEvent == "reached"
                ? Text(title: "\(club) reached its \(String(year)) goal", body: "\(goal). Well read, everyone.")
                : Text(title: "\(actor) set a \(String(year)) goal for \(club)", body: "\(goal). Everything you read counts.")
        case "club_quest":
            return Text(
                title: "\(club) completed a quest",
                body: Competition.questTitle(kind: d.questKind ?? "pages", month: d.month, target: d.target ?? 0, bookTitle: d.bookTitle)
            )
        case "report":
            // Only for the people who run Book Worms.
            let about = d.subjectType == "user" ? "a person" : d.subjectType == "review_reply" ? "a reply to a review" : d.subjectType == "shelf_reply" ? "a reply under a shelf" : d.subjectType == "guestbook" ? "a guestbook note" : d.subjectType == "friend_note" ? "a note between friends" : d.subjectType == "message" ? "a message" : d.subjectType.map { "a \($0)" } ?? "something"
            let reasons = [
                "spam": "Spam", "harassment": "Harassment", "hate": "Hate speech", "sexual": "Sexual content",
                "spoilers": "Unmarked spoilers", "piracy": "Piracy", "other": "Other",
            ]
            return Text(
                title: count <= 1 ? "New report about \(about)" : "\(count) new reports to review",
                body: count <= 1 ? d.reason.map { "Reason: \(reasons[$0] ?? $0). Review it within 24 hours." } : "Review them within 24 hours."
            )
        case "feedback":
            // Only for the people who run Book Worms.
            return Text(
                title: count > 1 ? "\(count) new feedback notes"
                    : d.source == "testflight" ? "New TestFlight feedback"
                    : "New feedback from the \(d.platform == "web" ? "website" : "iPhone app")",
                body: count <= 1 ? d.snippet.map { "\u{201C}\($0)\u{201D}" } : "Read them in the inbox."
            )
        default:
            return Text(title: "Something new in Book Worms", body: nil)
        }
    }

    /// Meeting time in this phone's zone.
    private var meetingWhen: String? {
        data.startsAt.flatMap(Timestamp.date).map { DateFormatting.text($0, "EEE, MMM d, h:mm a") }
    }

    /// "now", "5m", "2h", "3d", "4w".
    func age(now: Date = Date()) -> String { Self.age(of: updatedAt, now: now) }

    static func age(of at: String, now: Date = Date()) -> String {
        guard let date = ISO8601.parse(at) else { return "" }
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        return days < 7 ? "\(days)d" : "\(days / 7)w"
    }

    // MARK: Where it goes

    var destination: Destination {
        let d = data
        switch kind {
        case "friend_request":
            return .friends
        case "friend_accepted":
            return d.username.map { .person($0) } ?? .friends
        case "guestbook":
            return d.profileUsername.map { .person($0) } ?? .list
        case "recommendation":
            // The book to add is in "For you" on Social's Friends half.
            return .friends
        case "buddy_invite", "buddy_joined", "buddy_week":
            return subjectId.map { .buddyRead($0) } ?? .friends
        case "recommendation_added", "spot_note", "spot_note_reached":
            // The note is in the book's Friends row, under More.
            return d.bookId.map { .book($0) } ?? .friends
        case "finish_behind":
            // The date is in the book's Finish by row, under More.
            return d.bookId.map { .book($0) } ?? .list
        case "loan_request", "loan_past_due", "loan_more_time", "loan_returned":
            // Your copy: who asked and who has it is in the book's Lend row, under More.
            return d.bookId.map { .book($0) } ?? .myLending
        case "loan_lent", "loan_asked_back", "loan_due":
            // A friend's copy: giving it back is under where you are in the book.
            return d.bookId.map { .book($0) } ?? .lending
        case "file_request", "file_lent", "file_asked_back":
            // The answer, saving it and giving it back are all on the book in the club's library.
            return clubId.map { .club(.library($0)) } ?? .list
        case "message", "club_message", "message_reply":
            return subjectId.map { .chat($0) } ?? .messages
        case "club_invite":
            // You can't open the club until you've joined: the invite is in Social, under Clubs.
            return .clubs
        case "reply", "discussion", "club_read":
            if let clubId, let clubBookId = d.clubBookId { return .club(.discussion(clubId: clubId, clubBookId: clubBookId)) }
        case "meeting_new", "meeting_changed", "meeting_reminder":
            if let clubId, let meetingId = d.meetingId { return .club(.meeting(clubId: clubId, meetingId: meetingId)) }
        case "meeting_cancelled":
            if let clubId { return .club(.meetings(clubId)) }
        case "round_nominating", "round_voting", "nomination_removed":
            if let clubId { return .club(.vote(clubId)) }
        case "poll":
            if let clubId { return .club(.polls(clubId)) }
        case "member_joined":
            if people <= 1, let username = d.username { return .person(username) }
        case "review_reply":
            // The review with its replies.
            return d.userBookId.map { .review($0) } ?? .cheers
        case "shelf_reply":
            // The shelf's page, at the replies.
            return d.collectionId.map { Destination.shelf($0, replies: true) } ?? .cheers
        case "shelf_suggestion", "shelf_suggestion_added", "shelf_copied":
            return d.collectionId.map { Destination.shelf($0, replies: false) } ?? .cheers
        case "friend_review":
            // One review opens; several are in Friend activity.
            return (d.count ?? 1) <= 1 ? d.userBookId.map { .review($0) } ?? .cheers : .cheers
        case "cheer":
            // A cheer on what you made of a book opens it, with the replies.
            if let copy = d.userBookId { return .review(copy) }
            // A cheer on a shelf you shared opens the shelf's page.
            if let shelf = d.collectionId { return .shelf(shelf, replies: false) }
            // Social → Friends, Friend activity: every cheer lately, not the book or their profile.
            return .cheers
        case "duel_challenge", "duel_accepted", "duel_result":
            return .league
        case "club_goal":
            return clubId.map { .club(.goal($0, year: d.year)) } ?? .club(.goals)
        case "report":
            return .web("reports")
        case "feedback":
            return .web("reports")
        default:
            break
        }
        return clubId.map { .club(.club($0)) } ?? .list
    }

    private var people: Int { max(1, data.actorIds?.count ?? 1) }

    /// "Mon, Jan 18" for a YYYY-MM-DD day, in UTC like every date-only value.
    static func weekdayMonthDay(_ day: String) -> String? { DateFormatting.text(day: day, "EEE, MMM d") }

    enum Destination: Hashable {
        case club(ClubRoute)
        case person(String)
        case book(UUID)
        /// One buddy read: join it, or see where everyone is.
        case buddyRead(UUID)
        /// A finished, rated or reviewed book with the replies under it (the website's /reviews/<id>).
        case review(UUID)
        /// A shelf's own page (the website's /shelves/<id>), at the replies when that's the news.
        case shelf(UUID, replies: Bool)
        case friends
        /// Social's Friends half, scrolled to Friend activity (the website's /friends#activity).
        case cheers
        /// League and duels, a page under Social's Friends half.
        case league
        /// Friends' lending shelf, a page under Social's Friends half, and one friend's copy on it.
        case lending
        case borrow(UUID)
        /// Book awards, a page under the Library's Discover, and one award on it.
        case awards
        case award(String)
        /// Your books in numbers, the page behind Stats (the website's /stats/numbers).
        case numbers
        /// Your own Lending shelf in the Library.
        case myLending
        /// Social's Clubs half itself (a club invite waits there).
        case clubs
        /// One conversation: a club's chat, or the messages with a friend.
        case chat(UUID)
        /// Social's Messages list.
        case messages
        case list
        /// A page that only exists on the website (the reports inbox), by its path.
        case web(String)
        /// Settings → Log Audible from a screenshot (bookworms.live/audible, and the notification the
        /// Audible shortcut posts when it's set up wrong).
        case audibleSetup
    }

    /// The same places from a website path (a push's `href`, or a bookworms.live link).
    static func destination(forPath path: String) -> Destination? {
        let pieces = path.split(separator: "#", maxSplits: 1)
        let address = pieces.first?.split(separator: "?", maxSplits: 1).first ?? ""
        let parts = address.split(separator: "/").map(String.init)
        let fragment = pieces.count > 1 ? String(pieces[1]) : nil
        switch parts.first {
        case "friends":
            if parts.count > 1 && parts[1].hasPrefix("league") { return .league }
            if parts.count > 1 && parts[1] == "lending" { return parts.count > 2 ? UUID(uuidString: parts[2]).map(Destination.borrow) ?? .lending : .lending }
            return fragment == "activity" ? .cheers : .friends
        case "buddy-reads": return parts.count > 1 ? UUID(uuidString: parts[1]).map(Destination.buddyRead) ?? .friends : .friends
        case "reviews": return parts.count > 1 ? UUID(uuidString: parts[1]).map(Destination.review) ?? .cheers : .cheers
        case "shelves": return parts.count > 1 ? UUID(uuidString: parts[1]).map { Destination.shelf($0, replies: fragment == "replies") } ?? .cheers : .cheers
        case "messages": return parts.count > 1 ? UUID(uuidString: parts[1]).map(Destination.chat) ?? .messages : .messages
        case "notifications": return .list
        case "shelf":
            if parts.count > 2, parts[1] == "discover", parts[2] == "awards" { return parts.count > 3 ? .award(parts[3]) : .awards }
            return pieces[0].contains("shelf=lending") ? .myLending : nil
        case "audible": return .audibleSetup
        // A friend's (/people/<name>/numbers) opens their profile, which leads to it.
        case "stats": return parts.count > 1 && parts[1] == "numbers" ? .numbers : nil
        case "goal": return .club(.goals)
        case "reports": return .web("reports")
        case "people": return parts.count > 1 ? .person(parts[1]) : .friends
        case "books": return parts.count > 1 ? UUID(uuidString: parts[1]).map(Destination.book) : nil
        case "clubs":
            guard parts.count > 1 else { return .clubs }
            guard let clubId = UUID(uuidString: parts[1]) else { return nil }
            guard parts.count > 2 else { return .club(.club(clubId)) }
            switch parts[2] {
            case "books":
                // /clubs/<id>/books is the club's Books page; /clubs/<id>/books/<club book> a discussion.
                guard parts.count > 3 else { return .club(.books(clubId)) }
                return UUID(uuidString: parts[3]).map { .club(.discussion(clubId: clubId, clubBookId: $0)) }
            case "people": return fragment == "invite" ? .club(.invite(clubId)) : .club(.people(clubId))
            case "wishlists": return .club(.wishlists(clubId))
            case "library": return .club(.library(clubId))
            case "meetings":
                if parts.count > 3, let id = UUID(uuidString: parts[3]) { return .club(.meeting(clubId: clubId, meetingId: id)) }
                return .club(.meetings(clubId))
            case "vote": return .club(.vote(clubId))
            case "polls": return .club(.polls(clubId))
            case "goal": return .club(.goal(clubId, year: ClubGoal.year(inAddress: path)))
            default: return .club(.club(clubId))
            }
        default:
            return nil
        }
    }
}

/// The older name for `Timestamp.date`.
enum ISO8601 {
    static func parse(_ s: String) -> Date? { Timestamp.date(s) }
}

/// Settings → Notifications: which groups go to push and email. Mirrors DEFAULT_NOTIFY_PREFS.
struct NotifyPrefs: Equatable {
    struct Channels: Equatable, Codable {
        var push: Bool
        var email: Bool
    }

    static let categories: [(key: String, label: String, hint: String)] = [
        ("messages", "Messages", "From friends, and the first new one in a club's chat. Mute any chat from its menu."),
        ("replies", "Replies to you", "When someone answers your comment, your review or a shelf you shared."),
        ("discussion", "Club discussions", "New posts you can read without spoilers. Several posts fold into one."),
        ("meetings", "Meetings", "New, moved and canceled meetings, and a reminder the day before."),
        ("clubs", "Club news", "Votes, polls, the next club read, finished quests, club goals, being made a club's owner, and new members (for admins)."),
        ("friends", "Friends and invites", "Friend requests, duels, club invites, guestbook notes, books and notes friends send you, buddy reads, books you lend and borrow, books friends suggest for your shelves, and when someone accepts your request."),
        ("cheers", "Cheers", "When friends cheer your reading."),
        ("reviews", "Friends' reviews", "When a friend writes a review. Off, their reviews still show in Friends, under Activity."),
        ("goals", "Your goals", "When you fall behind on a book you want to finish by a date."),
    ]

    /// Everything but messages can also go to email. A message never does.
    static func canEmail(_ category: String) -> Bool { category != "messages" }

    static let defaults: [String: Channels] = [
        "messages": .init(push: true, email: false),
        "replies": .init(push: true, email: true),
        "discussion": .init(push: true, email: false),
        "meetings": .init(push: true, email: true),
        "clubs": .init(push: true, email: false),
        "friends": .init(push: true, email: true),
        "cheers": .init(push: false, email: false),
        "reviews": .init(push: false, email: false),
        "goals": .init(push: true, email: false),
    ]

    var values: [String: Channels] = Self.defaults

    init(stored: [String: PartialChannels]? = nil) {
        for (key, partial) in stored ?? [:] where values[key] != nil {
            if let push = partial.push { values[key]?.push = push }
            if let email = partial.email { values[key]?.email = email }
        }
    }

    struct PartialChannels: Codable {
        var push: Bool?
        var email: Bool?
    }
}
