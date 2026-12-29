import Foundation
import Supabase

/// One of the reader's clubs that has this book (`club_books`; RLS only shows their clubs).
struct BookClubRead: Decodable, Identifiable {
    let id: UUID
    /// "current", "upcoming" or "finished".
    let status: String
    let club: Club

    struct Club: Decodable {
        let id: UUID
        let name: String
    }
}

/// A coming club meeting about the book.
struct BookMeeting: Decodable, Identifiable {
    let id: UUID
    let clubId: UUID
    let clubBookId: UUID?
    let title: String
    let startsAt: String

    enum CodingKeys: String, CodingKey {
        case id, title
        case clubId = "club_id"
        case clubBookId = "club_book_id"
        case startsAt = "starts_at"
    }

    var date: Date? { Timestamp.date(startsAt) }
}

/// A club and this book, as the "With your people" card shows it. Same as ClubContext on the web.
struct BookClubContext: Identifiable {
    let clubBookId: UUID
    let clubId: UUID
    let clubName: String
    let status: String
    /// Unread discussion comments, for the club's current read.
    var newComments = 0
    var meeting: BookMeeting?
    var race: [RaceRow] = []

    var id: UUID { clubBookId }
}

extension AuroraAPI {
    /// Description, genres, year, pages and audiobook length. The website fills the description
    /// in from Open Library or Google Books the first time anyone opens the book.
    func bookDetails(bookId: UUID) async throws -> BookDetails {
        let data = try await webRequest("api/v1/books/\(bookId.uuidString.lowercased())/details")
        return try JSONDecoder().decode(BookDetails.self, from: data)
    }

    /// Friends and clubmates who have the book, in the order the page lists them.
    func bookPeople(bookId: UUID) async throws -> [BookPerson] {
        struct Params: Encodable { let p_book: UUID }
        let rows: [BookPerson] = try await client.rpc("book_people", params: Params(p_book: bookId)).execute().value
        return BookPageCopy.sortPeople(rows)
    }

    func bookClubReads(bookId: UUID) async throws -> [BookClubRead] {
        try await client
            .from("club_books")
            .select(Reads.clubReadColumns)
            .eq("book_id", value: bookId.uuidString)
            .execute()
            .value
    }

    /// Coming meetings about any of these club reads, soonest first.
    func bookMeetings(clubBookIds: [UUID]) async throws -> [BookMeeting] {
        guard !clubBookIds.isEmpty else { return [] }
        return try await client
            .from("meetings")
            .select(Reads.nextMeetingColumns)
            .in("club_book_id", values: clubBookIds.map(\.uuidString))
            .gt("starts_at", value: Timestamp.string(Date()))
            .order("starts_at")
            .limit(10)
            .execute()
            .value
    }

    /// Everything "With your people" shows about the reader's clubs and this book: which clubs
    /// have it, their next meeting, where everyone is, and how much discussion is new.
    func bookClubs(bookId: UUID) async -> [BookClubContext] {
        guard let reads = try? await bookClubReads(bookId: bookId), !reads.isEmpty else { return [] }
        let current = reads.filter { $0.status == "current" }
        async let meetingsLoad = bookMeetings(clubBookIds: reads.filter { $0.status != "finished" }.map(\.id))
        var cards: [UUID: ClubCard] = [:]
        var races: [UUID: [RaceRow]] = [:]
        if !current.isEmpty {
            // New comments come with the club cards; without them the card still works.
            async let cardsLoad = clubCards()
            for read in current {
                races[read.id] = (try? await clubRace(clubBookId: read.id)) ?? []
            }
            cards = await cardsLoad
        }
        let meetings = (try? await meetingsLoad) ?? []
        let order = ["current": 0, "upcoming": 1, "finished": 2]
        return reads
            .map { read -> BookClubContext in
                let card = cards[read.club.id]
                return BookClubContext(
                    clubBookId: read.id, clubId: read.club.id, clubName: read.club.name, status: read.status,
                    newComments: card?.clubBookId == read.id ? (card?.newComments ?? 0) : 0,
                    meeting: meetings.first { $0.clubBookId == read.id },
                    race: races[read.id] ?? []
                )
            }
            .sorted { (order[$0.status] ?? 9) < (order[$1.status] ?? 9) }
    }

    /// One tap on the book page's stars: saves just the rating (1–10, nil clears it), leaving
    /// moods, pace and the review alone.
    func setRating(shelfEntryId: UUID, rating: Int?) async throws {
        struct Update: Encodable {
            let rating: Int?
            enum CodingKeys: String, CodingKey { case rating }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(rating, forKey: .rating) // explicit null clears it
            }
        }
        try await client
            .from("user_books")
            .update(Update(rating: rating), returning: .minimal)
            .eq("id", value: shelfEntryId.uuidString)
            .execute()
    }
}

/// What the book page loads beyond the shelf entry: the book's details, outside ratings,
/// and the friends, clubmates and clubs that have it. Shared by the page for a book of
/// yours and for one you haven't added (both BookDetailView).
@MainActor
@Observable
final class BookPageModel {
    private(set) var details: BookDetails?
    private(set) var ratings: BookRatings?
    private(set) var people: [BookPerson] = []
    private(set) var reviews: [FriendReview] = []
    /// The same readers' copies (and yours) as cards: the cheers and replies on what each made
    /// of it. Without them the reviews still show.
    private var reviewCards: [ReviewCard] = []
    private var reviewCardsLoaded: Date?
    private(set) var clubs: [BookClubContext] = []
    /// Who finished it in how many days and who is reading it now, and your own pages an hour.
    private var times: [FinishTime] = []
    private(set) var speeds: [BookSpeed] = []
    private(set) var me: UUID?
    /// The reader's "hide strong language" setting, for friends' reviews.
    private(set) var filterProfanity = true
    /// True once friends and clubs have answered, so "nobody yet" isn't shown while loading.
    private(set) var peopleLoaded = false
    /// "Get a copy" as the website sent it, and whether this reader's App Store allows links
    /// to shops (the US one does). Until the App Store answers, only free copies show.
    private var allCopies: GetACopy?
    /// Friends' paper copies of it, for "Borrow Priya's copy"; none once you have one of them.
    private(set) var borrowOffers: [FriendCopy] = []
    private var purchaseLinks = false
    private var loadedFor: UUID?

    var headline: BookPageCopy.Headline? { ratings.flatMap(BookPageCopy.headlineRating) }

    /// Finish times, once it's known which of them is you. None with nobody but you in them.
    var finishTimes: [FinishTime] {
        guard let me, times.contains(where: { $0.userId != me }) else { return [] }
        return times
    }

    /// The "Get a copy" card this phone may show, or nil.
    var copies: GetACopy? { allCopies?.shown(purchaseLinks: purchaseLinks) }

    /// The review cards as they show now: a cheer or reply made since they loaded, here or on
    /// the review's own page, is already counted (ReviewNews).
    var cards: [ReviewCard] {
        reviewCards.map { ReviewNews.shared.current($0, loadedAt: reviewCardsLoaded) }
    }

    /// Shows the cheer at once, then saves. False when saving failed (the cards are loaded again).
    func cheer(_ cheer: Cheer, on card: ReviewCard, give: Bool, api: AuroraAPI) async -> Bool {
        guard let me else { return true }
        ReviewNews.shared.note(card.cheered(cheer, by: me, given: give))
        do {
            try await api.setReviewCheer(cheer, on: card.id, given: give)
            AchievementCenter.shared.somethingSaved()
            return true
        } catch {
            ReviewNews.shared.note(card)
            if let fresh = try? await api.bookReviewCards(bookId: card.book.id) { setCards(fresh, hidden: hiddenBuddies) }
            return false
        }
    }

    /// Buddies whose review waits until you finish too: their card waits with it.
    private var hiddenBuddies: Set<UUID> = []

    private func setCards(_ cards: [ReviewCard], hidden: Set<UUID>) {
        hiddenBuddies = hidden
        reviewCards = cards.filter { !$0.waits && !hidden.contains($0.user.id) }
        reviewCardsLoaded = .now
    }

    /// The next meeting about this book in any of the reader's clubs.
    var nextMeeting: BookMeeting? {
        clubs.compactMap(\.meeting).min { $0.startsAt < $1.startsAt }
    }

    /// `force`: pull to refresh asks again for a book that's already loaded.
    func load(api: AuroraAPI, bookId: UUID, force: Bool = false) async {
        guard force || loadedFor != bookId else { return }
        loadedFor = bookId
        // Each part shows as soon as it answers; the outside catalogs can be slow.
        async let details: Void = loadDetails(api, bookId)
        async let ratings: Void = loadRatings(api, bookId)
        async let people: Void = loadPeople(api, bookId)
        async let copies: Void = loadCopies(api, bookId)
        async let offers: Void = loadBorrowOffers(api: api, bookId: bookId)
        me = try? await api.currentUserId()
        if let profile = try? await api.editableProfile() { filterProfanity = profile.filterProfanity }
        _ = await (details, ratings, people, copies, offers)
    }

    /// Also after asking for one, or giving one back.
    func loadBorrowOffers(api: AuroraAPI, bookId: UUID) async {
        let copies = await api.friendsLending(bookId: bookId)
        borrowOffers = copies.contains(where: \.withMe) ? [] : copies
    }

    private func loadCopies(_ api: AuroraAPI, _ bookId: UUID) async {
        // The storefront comes first: the website only adds referral codes for the US store.
        let allowed = await CopyStorefront.allowsPurchaseLinks()
        allCopies = try? await api.getACopy(bookId: bookId, usStorefront: allowed)
        purchaseLinks = allowed
    }

    private func loadDetails(_ api: AuroraAPI, _ bookId: UUID) async {
        details = try? await api.bookDetails(bookId: bookId)
    }

    private func loadRatings(_ api: AuroraAPI, _ bookId: UUID) async {
        ratings = try? await api.bookRatings(bookId: bookId)
    }

    private func loadPeople(_ api: AuroraAPI, _ bookId: UUID) async {
        async let people = api.bookPeople(bookId: bookId)
        async let reviews = api.friendsReviews(bookId: bookId)
        async let clubs = api.bookClubs(bookId: bookId)
        async let reads = api.myBuddyReads()
        async let cards = api.bookReviewCards(bookId: bookId)
        self.people = (try? await people) ?? []
        // Buddies' reviews stay hidden until the reader finishes too (book_people() already
        // hides their ratings the same way).
        let hidden = FriendNoteCopy.buddiesHidingReviews(await reads, bookId: bookId, me: try? await api.currentUserId())
        self.reviews = ((try? await reviews) ?? []).filter { !hidden.contains($0.userId) }
        setCards((try? await cards) ?? [], hidden: hidden)
        self.clubs = await clubs
        peopleLoaded = true
    }

    /// Whenever your library does: finishing the book puts you in the list, and shows your speed.
    func loadTimes(api: AuroraAPI, bookId: UUID, finished: Bool) async {
        async let times = api.finishTimes(bookId: bookId)
        if finished, let fresh = try? await api.myReadingSpeeds(bookId: bookId) { speeds = fresh }
        if let fresh = try? await times { self.times = fresh }
    }

    /// After something changed that this page shows (a rating, a new log): friends and clubs again.
    func reloadPeople(api: AuroraAPI, bookId: UUID) async {
        async let ratings = api.bookRatings(bookId: bookId)
        async let clubs = api.bookClubs(bookId: bookId)
        if let fresh = try? await ratings { self.ratings = fresh }
        self.clubs = await clubs
    }
}
