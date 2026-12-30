import XCTest
@testable import Aurora

/// Club cards, chapter-first spoiler levels, New markers and reactions. Same cases as
/// src/domain/club-cards.test.ts and src/domain/discussion.test.ts.
final class ClubCardsDiscussionTests: XCTestCase {
    private let me = UUID()
    private let ana = UUID()
    private let ben = UUID()

    private let chapters: [Chapters.Chapter] = [
        .init(index: 0, title: "Prologue", startPercent: 0, endPercent: 4.2),
        .init(index: 1, title: "Chapter 1", startPercent: 4.2, endPercent: 30),
        .init(index: 2, title: "Chapter 2", startPercent: 30, endPercent: 61.5),
        .init(index: 3, title: "Chapter 3", startPercent: 61.5, endPercent: 100),
    ]

    private func comment(_ author: UUID, _ anchor: Double, _ at: String, deleted: Bool = false) -> DiscussionComment {
        DiscussionComment(
            id: UUID(), parentId: nil, authorId: author, body: "text", anchorPercent: anchor, anchorLabel: nil,
            createdAt: at, editedAt: nil, deletedAt: deleted ? "2026-12-09T00:00:00Z" : nil, hiddenAt: nil, author: nil
        )
    }

    // MARK: Club cards

    func testClubCardWords() {
        XCTAssertEqual(ClubCardCopy.newComments(0), "No new comments")
        XCTAssertEqual(ClubCardCopy.newComments(1), "1 new comment")
        XCTAssertEqual(ClubCardCopy.newComments(4), "4 new comments")
        XCTAssertEqual(ClubCardCopy.myProgress(nil), "You haven't started")
        XCTAssertEqual(ClubCardCopy.myProgress(43.7), "You 43%")
        XCTAssertEqual(ClubCardCopy.myProgress(100), "You finished")
        XCTAssertEqual(ClubCardCopy.clubProgress(average: 50.6, readers: 3), "Club average 51%")
        XCTAssertNil(ClubCardCopy.clubProgress(average: nil, readers: 0))
        XCTAssertNil(ClubCardCopy.clubProgress(average: 20, readers: 0))
    }

    func testRoundWords() {
        XCTAssertEqual(ClubCardCopy.roundLine(voting: true, nominations: 3), "Voting is open: 3 nominations")
        XCTAssertEqual(ClubCardCopy.roundLine(voting: true, nominations: 1), "Voting is open: 1 nomination")
        XCTAssertEqual(ClubCardCopy.roundLine(voting: false, nominations: 2), "Taking nominations: 2 so far")
        XCTAssertEqual(ClubCardCopy.roundLine(voting: false, nominations: 0), "Taking nominations for the next book")
        XCTAssertEqual(ClubCardCopy.roundAction(voting: true), "Vote")
        XCTAssertEqual(ClubCardCopy.roundAction(voting: false), "Nominate")
    }

    func testClubCardDecodesWhatTheDatabaseSends() throws {
        let club = UUID(), book = UUID(), round = UUID()
        let json = """
        [{"club_id":"\(club)","club_book_id":"\(book)","book_id":"\(book)","book_title":"Piranesi","book_authors":["Susanna Clarke"],
          "cover_url":null,"my_percent":43.5,"my_status":"reading","average_percent":51.25,"readers":3,"new_comments":2,
          "meeting_id":"\(UUID())","meeting_title":"Halfway","meeting_starts_at":"2026-12-20T19:00:00+00:00","meeting_timezone":"America/New_York",
          "round_id":null,"round_status":null,"nominations":0},
         {"club_id":"\(UUID())","club_book_id":null,"book_id":null,"book_title":null,"book_authors":null,"cover_url":null,
          "my_percent":null,"my_status":null,"average_percent":null,"readers":0,"new_comments":0,
          "meeting_id":null,"meeting_title":null,"meeting_starts_at":null,"meeting_timezone":null,
          "round_id":"\(round)","round_status":"voting","nominations":3}]
        """
        let cards = try JSONDecoder().decode([ClubCard].self, from: Data(json.utf8))
        XCTAssertEqual(cards[0].clubId, club)
        XCTAssertEqual(cards[0].bookTitle, "Piranesi")
        XCTAssertEqual(cards[0].myPercent, 43.5)
        XCTAssertEqual(cards[0].newComments, 2)
        XCTAssertNotNil(cards[0].meetingStart)
        XCTAssertNil(cards[0].openRound)
        XCTAssertNil(cards[1].clubBookId)
        XCTAssertEqual(cards[1].openRound?.id, round)
        XCTAssertEqual(cards[1].openRound?.voting, true)
        XCTAssertEqual(cards[1].openRound?.nominations, 3)
    }

    // MARK: The club on the card of the book you're reading (same cases as club-cards.test.ts)

    func testTheClubOnTheBookCard() {
        let stoner = UUID(), dune = UUID()
        func club(on book: UUID? = nil, clubBookId: UUID? = UUID(), readers: Int = 2, meets: String? = nil) -> ClubCard {
            ClubCard(clubId: UUID(), clubBookId: clubBookId, bookId: book ?? stoner, bookTitle: nil, bookAuthors: nil, coverUrl: nil,
                     myPercent: 2, averagePercent: 20, readers: readers, newComments: 0,
                     meetingId: meets == nil ? nil : UUID(), meetingTitle: nil, meetingStartsAt: meets,
                     roundId: nil, roundStatus: nil, nominations: 0)
        }
        XCTAssertNil(ClubCardCopy.reading(stoner, in: []))
        XCTAssertNil(ClubCardCopy.reading(stoner, in: [club(on: dune), club(clubBookId: nil)]))
        let small = club()
        XCTAssertEqual(ClubCardCopy.reading(stoner, in: [club(on: dune), small])?.clubId, small.clubId)

        let soon = club(meets: "2027-01-10T19:00:00+00:00")
        let later = club(readers: 9, meets: "2027-01-20T19:00:00+00:00")
        let big = club(readers: 5)
        XCTAssertEqual(ClubCardCopy.reading(stoner, in: [big, later, soon])?.clubId, soon.clubId)
        XCTAssertEqual(ClubCardCopy.reading(stoner, in: [small, big])?.clubId, big.clubId)
    }

    func testTheBookCardsClubLine() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        func line(_ meeting: Date?, _ finishBy: String?) -> String {
            ClubCardCopy.bookCardLine(clubName: "The Night Readers", meeting: meeting, finishBy: finishBy, today: "2026-12-30", zone: zone)
        }
        // 1 AM in London on the 11th is still the 10th in New York.
        let meeting = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-11T01:00:00Z"))
        XCTAssertEqual(line(meeting, "2027-01-16"), "Your club meets Sun, Jan 10")
        XCTAssertEqual(line(nil, "2027-01-16"), "Your club finishes by Jan 16")
        XCTAssertEqual(line(nil, "2026-12-30"), "Your club finishes by Dec 30")
        XCTAssertEqual(line(nil, "2026-12-29"), "With The Night Readers")
        XCTAssertEqual(line(nil, nil), "With The Night Readers")
    }

    /// The card's own percent moves you at once; somebody who finished stays at the end.
    func testYourPlaceOnTheBookCardIsTheCardsOwn() {
        func club(_ status: String) -> BookCardClub {
            BookCardClub(clubId: UUID(), clubBookId: UUID(), bookId: UUID(), line: "", race: [
                RaceRow(userId: me, progressPercent: 10, status: status, weekAgoPercent: 0),
                RaceRow(userId: ana, progressPercent: 30, status: "reading", weekAgoPercent: 0),
            ], me: me)
        }
        XCTAssertEqual(club("reading").rows(myPercent: 42).map(\.progressPercent), [42, 30])
        XCTAssertEqual(club("finished").rows(myPercent: 42).map(\.progressPercent), [10, 30])
    }

    // MARK: The menu behind a card

    private func card(clubBookId: UUID? = nil, bookId: UUID? = nil, meetingId: UUID? = nil, roundStatus: String? = nil) -> ClubCard {
        ClubCard(clubId: me, clubBookId: clubBookId, bookId: bookId, bookTitle: nil, bookAuthors: nil, coverUrl: nil,
                 myPercent: nil, averagePercent: nil, readers: 0, newComments: 0,
                 meetingId: meetingId, meetingTitle: nil, meetingStartsAt: nil,
                 roundId: roundStatus == nil ? nil : UUID(), roundStatus: roundStatus, nominations: 0)
    }

    func testClubMenuGoesToEverythingTheCardShowsClubFirst() {
        let clubBook = UUID(), book = UUID(), meeting = UUID()
        let places = ClubMenu.places(clubId: me, card: card(clubBookId: clubBook, bookId: book, meetingId: meeting, roundStatus: "voting"))
        XCTAssertEqual(places.map(\.label), ["View club", "View book", "Discussion", "Vote", "Next meeting"])
        XCTAssertEqual(places.map(\.destination), [
            .club(.club(me)), .book(BookRoute(bookId: book)), .club(.discussion(clubId: me, clubBookId: clubBook)),
            .club(.vote(me)), .club(.meeting(clubId: me, meetingId: meeting)),
        ])
    }

    func testClubMenuLeavesOutWhatTheClubDoesNotHave() {
        XCTAssertEqual(ClubMenu.places(clubId: me, card: card(roundStatus: "nominating")).map(\.label), ["View club", "Nominate"])
        XCTAssertEqual(ClubMenu.places(clubId: me, card: card(roundStatus: "closed")).map(\.label), ["View club"])
        XCTAssertEqual(ClubMenu.places(clubId: me, card: nil).map(\.label), ["View club"])
    }

    func testClubMenuOffersLoggingOrStartingTheBook() {
        let book = UUID()
        XCTAssertEqual(ClubMenu.reading(bookId: book, percent: 40), .log)
        XCTAssertEqual(ClubMenu.reading(bookId: book, percent: 0), .log)
        XCTAssertEqual(ClubMenu.reading(bookId: book, percent: nil), .start)
        XCTAssertNil(ClubMenu.reading(bookId: book, percent: 100))
        XCTAssertNil(ClubMenu.reading(bookId: nil, percent: nil))
    }

    // MARK: Chapter-first spoiler level

    func testChipPrefersTheChapter() {
        XCTAssertEqual(DiscussionCopy.chip(34.6, label: "Chapter 12"), "Chapter 12")
        XCTAssertEqual(DiscussionCopy.chip(34.6, label: nil), "34%")
        XCTAssertEqual(DiscussionCopy.chip(0, label: " "), "Start")
    }

    func testChapterChoicesStartWhereYouAre() {
        let (choices, selected) = DiscussionCopy.chapterChoices(chapters, viewerPercent: 45)
        XCTAssertEqual(choices.map(\.title), ["Prologue", "Chapter 1", "Chapter 2"])
        XCTAssertEqual(choices[selected], ChapterChoice(title: "Chapter 2", anchor: 62, current: true))
        XCTAssertEqual(choices[0].anchor, 5)
    }

    func testReplyChoicesStartAtTheParentsChapter() {
        let (choices, selected) = DiscussionCopy.chapterChoices(chapters, viewerPercent: 45, floor: 30)
        XCTAssertEqual(choices.map(\.title), ["Chapter 1", "Chapter 2"])
        XCTAssertEqual(selected, 0)
    }

    func testNothingIsCurrentOnceFinishedAndNoChaptersMeansNoChoices() {
        XCTAssertFalse(DiscussionCopy.chapterChoices(chapters, viewerPercent: 100).choices.contains { $0.current })
        let none = DiscussionCopy.chapterChoices([], viewerPercent: 45)
        XCTAssertTrue(none.choices.isEmpty)
        XCTAssertEqual(none.selected, -1)
    }

    // MARK: New markers

    func testNewMarkers() {
        let news = DiscussionNews(newSince: "2026-12-10T12:00:00Z", unlockedFrom: 40)
        XCTAssertTrue(DiscussionCopy.isNew(comment(ana, 10, "2026-12-10T13:00:00Z"), news: news, me: me))
        XCTAssertTrue(DiscussionCopy.isNew(comment(ana, 55, "2026-12-01T00:00:00Z"), news: news, me: me))
        XCTAssertFalse(DiscussionCopy.isNew(comment(ana, 10, "2026-12-01T00:00:00Z"), news: news, me: me))
        // Never your own, never a deleted one, and nothing on a first visit.
        XCTAssertFalse(DiscussionCopy.isNew(comment(me, 55, "2026-12-10T13:00:00Z"), news: news, me: me))
        XCTAssertFalse(DiscussionCopy.isNew(comment(ana, 55, "2026-12-10T13:00:00Z", deleted: true), news: news, me: me))
        XCTAssertFalse(DiscussionCopy.isNew(comment(ana, 55, "2026-12-10T13:00:00Z"), news: .none, me: me))
        // Times as the database writes them, with microseconds.
        let precise = DiscussionNews(newSince: "2026-12-10T12:00:00.123456+00:00", unlockedFrom: nil)
        XCTAssertTrue(DiscussionCopy.isNew(comment(ana, 10, "2026-12-10T12:00:01.654321+00:00"), news: precise, me: me))
    }

    func testUnlockedCount() {
        let news = DiscussionNews(newSince: "2026-12-10T12:00:00Z", unlockedFrom: 40)
        let list = [comment(ana, 55, "2026-12-01T00:00:00Z"), comment(ben, 41, "2026-12-01T00:00:00Z"), comment(me, 60, "2026-12-01T00:00:00Z")]
        XCTAssertEqual(DiscussionCopy.unlocked(list, news: news, me: me), "2 comments unlocked since you were last here")
        XCTAssertEqual(DiscussionCopy.unlocked(Array(list.prefix(1)), news: news, me: me), "1 comment unlocked since you were last here")
        XCTAssertNil(DiscussionCopy.unlocked(list, news: .none, me: me))
        XCTAssertNil(DiscussionCopy.unlocked(list, news: DiscussionNews(newSince: nil, unlockedFrom: 90), me: me))
    }

    // MARK: Reactions

    func testTallyKeepsAFixedOrder() {
        let tally = DiscussionCopy.tally([
            .init(kind: "laugh", userId: ana),
            .init(kind: "love", userId: me),
            .init(kind: "love", userId: ana),
            .init(kind: "nope", userId: ana),
        ], me: me)
        XCTAssertEqual(tally, [
            ReactionTally(kind: "love", count: 2, mine: true),
            ReactionTally(kind: "laugh", count: 1, mine: false),
            ReactionTally(kind: "same", count: 0, mine: false),
            ReactionTally(kind: "wow", count: 0, mine: false),
        ])
        for kind in DiscussionCopy.reactions {
            XCTAssertNotNil(DiscussionCopy.reactionLabels[kind])
            XCTAssertNotNil(DiscussionCopy.reactionSymbols[kind])
        }
    }

    func testCommentDecodesWithAndWithoutReactions() throws {
        let id = UUID()
        let base = "\"id\":\"\(id)\",\"parent_id\":null,\"author_id\":\"\(ana)\",\"body\":\"hi\",\"anchor_percent\":12,\"anchor_label\":\"Chapter 2\",\"created_at\":\"2026-12-10T12:00:00Z\",\"edited_at\":null,\"deleted_at\":null,\"hidden_at\":null,\"author\":null"
        let with = try JSONDecoder().decode(DiscussionComment.self, from: Data("{\(base),\"reactions\":[{\"kind\":\"love\",\"user_id\":\"\(me)\"}]}".utf8))
        XCTAssertEqual(with.reactions, [.init(kind: "love", userId: me)])
        let without = try JSONDecoder().decode(DiscussionComment.self, from: Data("{\(base)}".utf8))
        XCTAssertNil(without.reactions)
    }

    /// Same cases as "postProblem" in src/domain/discussion.test.ts.
    func testAFailedPostAsksAboutTheClubOnlyWhenTheClubRefusedIt() {
        struct Refused: Error {}
        XCTAssertEqual(DiscussionCopy.postProblem(Refused(), code: "42501"), "Couldn't post that. Are you still in this club?")
        XCTAssertEqual(DiscussionCopy.postProblem(Refused(), code: "23503"), "Couldn't post that. Try again.")
        XCTAssertEqual(DiscussionCopy.postProblem(URLError(.notConnectedToInternet), code: nil), "Couldn't post that. \(ErrorText.offline)")
        XCTAssertEqual(DiscussionCopy.postProblem(URLError(.timedOut), code: nil), "Couldn't post that. \(ErrorText.unreachable)")
    }

    // MARK: Two-column Home

    /// Same cases as "moderation" in src/domain/domain.test.ts.
    func testWordFilterLeavesTitlesAndAuthorsAlone() {
        XCTAssertEqual(DiscussionCopy.display("What the shit", filter: true), "What the s•••")
        XCTAssertEqual(DiscussionCopy.display("Scunthorpe and Dickens", filter: true), "Scunthorpe and Dickens")
        XCTAssertEqual(
            DiscussionCopy.display("Moby-Dick by Melville, then Philip K. Dick", filter: true),
            "Moby-Dick by Melville, then Philip K. Dick"
        )
        XCTAssertEqual(DiscussionCopy.display("The Gentleman Bastard books", filter: true), "The Gentleman Bastard books")
        XCTAssertEqual(DiscussionCopy.display("don't be a dick, you bastard", filter: true), "don't be a d•••, you b••••••")
        XCTAssertEqual(DiscussionCopy.display("shit", filter: false), "shit")
    }

    func testHomeGoesTwoColumnsOnAnUnfoldedDuo() {
        XCTAssertFalse(HomeLayout.twoColumns(width: 390)) // iPhone
        XCTAssertFalse(HomeLayout.twoColumns(width: 466)) // Duo folded
        XCTAssertTrue(HomeLayout.twoColumns(width: 669)) // Duo unfolded, upright
        XCTAssertTrue(HomeLayout.twoColumns(width: 951)) // Duo unfolded, sideways
        // Sideways the columns stack on their own; upright keeps the rows of equal height.
        XCTAssertFalse(HomeLayout.stackedColumns(width: 669))
        XCTAssertTrue(HomeLayout.stackedColumns(width: 951))
        // The shorter This week is for two columns, at everyday text sizes.
        XCTAssertFalse(HomeLayout.compactWeek(width: 466, largeText: false))
        XCTAssertTrue(HomeLayout.compactWeek(width: 669, largeText: false))
        XCTAssertTrue(HomeLayout.compactWeek(width: 951, largeText: false))
        XCTAssertFalse(HomeLayout.compactWeek(width: 1229, largeText: true))
        // Accessibility text sizes: one column unless the window is very wide.
        XCTAssertFalse(HomeLayout.twoColumns(width: 704, largeText: true))  // iPad mini, upright
        XCTAssertFalse(HomeLayout.twoColumns(width: 912, largeText: true))  // iPad Pro 13-inch, upright
        XCTAssertTrue(HomeLayout.twoColumns(width: 1229, largeText: true))  // iPad Pro 13-inch, sideways
    }

    /// Upright on an unfolded Duo, the book's progress sits beside its cover.
    func testTheCoverInANarrowColumnLeavesRoomForItsProgress() {
        // Plenty of height: the width decides, and the progress keeps 100pt after the 14pt gap.
        let tall = HomeLayout.columnCoverWidth(in: CGSize(width: 264, height: 260))
        XCTAssertGreaterThanOrEqual(264 - 14 - tall, 100)
        XCTAssertLessThanOrEqual(tall * 1.5, 260)
        // At the height the card asks for, the cover fills it top to bottom.
        XCTAssertEqual(HomeLayout.columnCoverWidth(in: CGSize(width: 264, height: HomeLayout.columnCoverHeight)) * 1.5,
                       HomeLayout.columnCoverHeight, accuracy: 0.01)
        // Little height: the cover is exactly as tall as the space.
        XCTAssertEqual(HomeLayout.columnCoverWidth(in: CGSize(width: 264, height: 150)), 100)
        XCTAssertEqual(HomeLayout.columnCoverWidth(in: .zero), 0)
    }
}
