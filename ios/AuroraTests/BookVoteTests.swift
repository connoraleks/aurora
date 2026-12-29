import XCTest
@testable import Aurora

/// The book vote's words. Same cases as src/domain/book-vote.test.ts.
final class BookVoteTests: XCTestCase {
    private let robin = BookVote.Member(id: UUID(), name: "Robin Hale", isAdmin: true)
    private let sage = BookVote.Member(id: UUID(), name: "Sage Moss", isAdmin: false)
    private let priya = BookVote.Member(id: UUID(), name: "Priya Nair", isAdmin: false)
    private let leo = BookVote.Member(id: UUID(), name: "Leo Park", isAdmin: false)
    private var club: [BookVote.Member] { [robin, sage, priya] }

    private func by(_ who: UUID?, club fromOverlap: Bool = false) -> Nomination {
        let book = BookSummary(id: UUID(), title: "Glass Harbor", authors: ["A. Writer"], coverUrl: nil)
        return Nomination(id: UUID(), bookId: book.id, nominatedBy: who, fromOverlap: fromOverlap, pitch: nil, book: book, nominator: nil)
    }

    func testCountsPeopleNotBooks() {
        // Not the club's own books, and nobody who left.
        let (done, waiting) = BookVote.nominators(club, [by(robin.id), by(robin.id), by(sage.id, club: true), by(UUID()), by(nil)])
        XCTAssertEqual(done, [robin])
        XCTAssertEqual(waiting, [sage, priya])
    }

    func testNamesOneOrTwoItIsWaitingOn() {
        XCTAssertEqual(BookVote.nominatedLine(club, [by(robin.id), by(sage.id)], me: robin.id), "2 of 3 have nominated. Waiting on Priya.")
        XCTAssertEqual(BookVote.nominatedLine(club, [by(robin.id)], me: priya.id), "1 of 3 has nominated. Waiting on Sage and you.")
        XCTAssertEqual(BookVote.nominatedLine(club + [leo], [by(robin.id)], me: robin.id), "1 of 4 has nominated.")
        XCTAssertEqual(BookVote.nominatedLine(club, [], me: robin.id), "Nobody has nominated yet.")
        XCTAssertEqual(BookVote.nominatedLine(club, club.map { by($0.id) }, me: robin.id), "Everyone has nominated.")
    }

    func testSaysWhoOpensVoting() {
        func admin(_ m: BookVote.Member) -> BookVote.Member { .init(id: m.id, name: m.name, isAdmin: true) }
        XCTAssertEqual(BookVote.nominatingHelp(perMember: 2, club, me: sage.id), "Suggest up to 2 books. Voting starts when Robin opens it.")
        XCTAssertEqual(BookVote.nominatingHelp(perMember: 1, [robin, admin(sage), priya], me: priya.id), "Suggest up to 1 book. Voting starts when Robin or Sage opens it.")
        XCTAssertEqual(BookVote.nominatingHelp(perMember: 2, club, me: robin.id), "Suggest up to 2 books. Open voting when everyone's had a turn.")
        XCTAssertEqual(BookVote.nominatingHelp(perMember: 2, [robin, admin(sage), admin(leo)], me: priya.id), "Suggest up to 2 books. Voting starts when an admin opens it.")
    }

    func testAsksBeforeVotingOpens() {
        let back = "Nobody can add books while voting is open, but you can go back to nominations."
        let three = BookVote.openVoting(club, [by(robin.id), by(sage.id), by(robin.id)], me: robin.id)
        XCTAssertEqual(three.question, "Open voting on these 3 books?")
        XCTAssertEqual(three.detail, "Priya hasn't nominated yet. \(back)")
        let one = BookVote.openVoting(club, [by(priya.id)], me: robin.id)
        XCTAssertEqual(one.question, "Open voting on this one book?")
        XCTAssertEqual(one.detail, "You and Sage haven't nominated yet. \(back)")
        XCTAssertEqual(BookVote.openVoting(club, [by(sage.id), by(priya.id)], me: robin.id).detail, "You haven't nominated yet. \(back)")
        XCTAssertEqual(BookVote.openVoting(club + [leo], [by(robin.id)], me: robin.id).detail, "3 people haven't nominated yet. \(back)")
        XCTAssertEqual(BookVote.openVoting(club, club.map { by($0.id) }, me: robin.id).detail, back)
    }

    func testCountsVotes() {
        XCTAssertEqual((0 ... 4).map { BookVote.votedLine($0, of: 3) },
                       ["Nobody has voted yet.", "1 of 3 has voted.", "2 of 3 have voted.", "Everyone has voted.", "Everyone has voted."])
        XCTAssertEqual(BookVote.backDetail(voted: 0), "The books stay, and everyone can add more.")
        XCTAssertEqual(BookVote.backDetail(voted: 1), "The books stay, and everyone can add more. The 1 vote so far is cleared, since the books can change.")
        XCTAssertTrue(BookVote.backDetail(voted: 2).contains("The 2 votes so far are cleared"))
    }

    func testSaysWhyAVoteWasntSaved() {
        XCTAssertEqual(BookVote.ballotError("22023"), "The books changed. Check the list, then vote again.")
        XCTAssertEqual(BookVote.ballotError("42501"), "Voting isn't open right now.")
        XCTAssertEqual(BookVote.ballotError(nil), "Couldn't save your vote. Try again.")
    }

    func testSaysHowTheBookWasPickedAndWhereItWent() {
        XCTAssertEqual(BookVote.winnerLine(ballots: 3, nominations: 3, place: "upcoming"), "3 people voted. It's in the club's Up next.")
        XCTAssertEqual(BookVote.winnerLine(ballots: 1, nominations: 3, place: "current"), "1 person voted. The club is reading it now.")
        XCTAssertEqual(BookVote.winnerLine(ballots: 0, nominations: 1, place: nil), "Chosen without a vote.")
        XCTAssertEqual(BookVote.winnerLine(ballots: 0, nominations: 2, place: nil), "Closed before anyone voted.")
    }

    func testShowsTheOrderKeptOnThisDeviceOverTheOneSent() {
        let (a, b, c, gone) = (UUID(), UUID(), UUID(), UUID())
        XCTAssertEqual(BookVote.ballotOrder(kept: nil, sent: [a, b, c], books: [a, b, c]), [a, b, c])
        XCTAssertEqual(BookVote.ballotOrder(kept: [c, a], sent: [a, b, c], books: [a, b, c]), [c, a])
        // A book that left the round leaves both; one that joined it isn't ranked by itself.
        XCTAssertEqual(BookVote.ballotOrder(kept: [c, a], sent: [a], books: [a, b]), [a])
        XCTAssertEqual(BookVote.ballotOrder(kept: [gone], sent: [b, a], books: [a, b]), [b, a])
        XCTAssertEqual(BookVote.ballotOrder(kept: nil, sent: [], books: [a, b]), [], "a first ballot starts empty")
        // Everything taken off is a choice too.
        XCTAssertEqual(BookVote.ballotOrder(kept: [], sent: [a], books: [a]), [])
    }

    func testKeepsAnOrderForItsRoundAndReader() throws {
        let name = "ballot-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let kept = BookVote.KeptOrders(defaults: defaults)
        let (round, me, order) = (UUID(), UUID(), [UUID(), UUID()])
        XCTAssertNil(kept.order(round: round, reader: me))
        kept.keep(order, round: round, reader: me)
        XCTAssertEqual(kept.order(round: round, reader: me), order)
        XCTAssertNil(kept.order(round: round, reader: UUID()), "somebody else's order on this phone")
        kept.keep(nil, round: round, reader: me)
        XCTAssertNil(kept.order(round: round, reader: me))
    }

    func testSaysAChangedOrderIsNotAVoteYet() {
        XCTAssertEqual(BookVote.unsentLine(voted: false), "Not sent yet. This device keeps your order.")
        XCTAssertEqual(BookVote.unsentLine(voted: true), "Not saved yet. This device keeps your order.")
    }

    func testSaysWhatToDoOnTheBallotAtEachPoint() {
        XCTAssertEqual(BookVote.votingHelp(ranked: 0, left: 3, changing: false), "Tap the books in the order you want them, your favorite first.")
        XCTAssertEqual(BookVote.votingHelp(ranked: 1, left: 2, changing: false), "Tap the rest in order. A book you leave out gets no points.")
        XCTAssertEqual(BookVote.votingHelp(ranked: 3, left: 0, changing: false), "That's all of them. Drag to change the order.")
        XCTAssertEqual(BookVote.votingHelp(ranked: 1, left: 0, changing: false), "That's the only book this time.")
        XCTAssertEqual(BookVote.votingHelp(ranked: 2, left: 1, changing: true), "Change what you like. Your old vote counts until you save.")
        XCTAssertEqual([0, 1].map(BookVote.nextPlace), ["Your favorite", "Your next one"])
        XCTAssertEqual([0, 1].map(BookVote.trayTitle), ["On the ballot", "Left out for now"])
    }

    func testSaysWhatEveryoneIsWaitingFor() {
        XCTAssertEqual(BookVote.winnerWait(everyone: false, isAdmin: true), "The winner shows here once voting closes.")
        XCTAssertEqual(BookVote.winnerWait(everyone: true, isAdmin: true), "Close voting to see the winner.")
        XCTAssertEqual(BookVote.winnerWait(everyone: true, isAdmin: false), "The winner shows here once an admin closes voting.")
    }

    func testSaysWhatAStepYouLookBackAtWas() {
        XCTAssertEqual([1, 5].map { BookVote.onTheBallot("voting", books: $0) }, ["This is the book to vote on.", "These are the 5 books to vote on."])
        XCTAssertEqual([1, 5].map { BookVote.onTheBallot("closed", books: $0) }, ["This was the only book.", "The vote was between these 5 books."])
        XCTAssertEqual(BookVote.howYouVoted("The Salt Road"), "The Salt Road was your first pick.")
        XCTAssertEqual(BookVote.howYouVoted(nil), "You didn't vote in this round.")
    }

    func testMovesABookToAnotherPlace() {
        let (a, b, c) = (UUID(), UUID(), UUID())
        XCTAssertEqual(BookVote.movedTo([a, b, c], c, 0), [c, a, b])
        XCTAssertEqual(BookVote.movedTo([a, b, c], a, 1), [b, a, c])
        XCTAssertEqual(BookVote.movedTo([a, b, c], a, 9), [b, c, a])
        XCTAssertEqual(BookVote.movedTo([a, b, c], b, -1), [b, a, c])
    }

    func testNamesTheBookThatEndsWhenTheNextOneStarts() {
        let asked = ClubBooks.startQuestion("The Salt Road", ending: "The Lantern Keeper")
        XCTAssertEqual(asked.question, "Start The Salt Road now?")
        XCTAssertEqual(asked.detail, "The Lantern Keeper moves to the club's finished books. Its discussion stays open, and everyone keeps their own place.")
        XCTAssertNil(ClubBooks.startQuestion("The Salt Road", ending: nil).detail)
    }

    func testSaysHowManyHaveFinishedAndWhatTheWinnerWaitsFor() {
        XCTAssertEqual([(3, 5), (1, 5), (0, 5), (5, 5), (1, 1)].map { ClubBooks.finishedCount($0, of: $1) },
                       ["3 of 5 have finished it", "1 of 5 has finished it", "Nobody has finished it yet", "Everyone has finished it", "You've finished it"])
        XCTAssertEqual(ClubBooks.startsWhen("The Lantern Keeper", count: "3 of 5 have finished it"),
                       "An admin starts it when the club is done with The Lantern Keeper. 3 of 5 have finished it.")
        XCTAssertEqual(ClubBooks.startsWhen(nil, count: ""), "An admin starts it when the club is ready.")
    }

    func testShowsTheWinnerOnTheClubsPageWhileItWaits() {
        let admin = ClubBooks.winnerRow("The Salt Road", nominations: 3, isAdmin: true, current: "The Lantern Keeper")
        XCTAssertEqual([admin.title, admin.detail], ["The Salt Road won the vote", "Up next, when you're ready"])
        XCTAssertEqual(ClubBooks.winnerRow("The Salt Road", nominations: 3, isAdmin: false, current: "The Lantern Keeper").detail, "Up next, after The Lantern Keeper")
        let alone = ClubBooks.winnerRow("The Salt Road", nominations: 1, isAdmin: false, current: nil)
        XCTAssertEqual([alone.title, alone.detail], ["The Salt Road is next", "Up next"])
    }

    func testSaysSinceWhenTheClubReadsTheWinnerAndByWhen() throws {
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        func line(_ started: String?, _ by: String?) -> String { ClubBooks.startedLine(startedAt: started, finishBy: by, today: "2026-12-29", zone: newYork) }
        XCTAssertEqual(line("2026-12-29T17:00:00Z", "2027-01-31"), "Started today. Finish by January 31.")
        // Evening on the 27th in New York is the 28th in UTC.
        XCTAssertEqual(line("2026-12-28T02:00:00Z", nil), "Started December 27.")
        XCTAssertEqual(line(nil, nil), "")
    }

    func testLeadsWithTheWinnerForAWeekAndUntilItStarts() throws {
        let now = try XCTUnwrap(Timestamp.date("2026-12-27T12:00:00Z"))
        XCTAssertTrue(BookVote.winnerIsNews("2026-12-21T12:00:00Z", place: "current", now: now))
        XCTAssertFalse(BookVote.winnerIsNews("2026-12-20T11:00:00Z", place: "current", now: now))
        XCTAssertTrue(BookVote.winnerIsNews("2026-11-20T11:00:00Z", place: "upcoming", now: now))
        XCTAssertFalse(BookVote.winnerIsNews(nil, place: nil, now: now))
    }

    func testNamesTheWinnerByWhereItIsAndCountsItsPoints() {
        XCTAssertEqual(BookVote.winnerTitle("Dune", ballots: 3, place: "upcoming"), "Dune won")
        XCTAssertEqual(BookVote.winnerTitle("Dune", ballots: 0, place: "upcoming"), "Dune is next")
        XCTAssertEqual(BookVote.winnerTitle("Dune", ballots: 3, place: "current"), "You're all reading Dune")
        XCTAssertEqual([BookVote.pointsLine(13, firsts: 3), BookVote.pointsLine(1, firsts: 1), BookVote.pointsLine(7, firsts: 0)],
                       ["13 points, 3 first places", "1 point, 1 first place", "7 points"])
    }

    func testSaysWhatDecidedATie() {
        func book(_ title: String, _ points: Int, _ lowest: Int, _ firsts: Int) -> BookVote.TiedBook { .init(title: title, points: points, lowest: lowest, firsts: firsts) }
        XCTAssertEqual(BookVote.tieLine([book("Dune", 6, 2, 0), book("Stoner", 6, 3, 1), book("Emma", 5, 2, 1)]),
                       "Dune and Stoner tied on points. Dune won because nobody ranked it lower than 2nd.")
        XCTAssertEqual(BookVote.tieLine([book("Dune", 6, 3, 2), book("Stoner", 6, 3, 1)]), "Dune and Stoner tied on points. Dune won with more 1st places.")
        // A vote from before the lowest ranking counted.
        XCTAssertEqual(BookVote.tieLine([book("Stoner", 6, 3, 1), book("Dune", 6, 2, 0)]), "Stoner and Dune tied on points. Stoner won with more 1st places.")
        XCTAssertEqual(BookVote.tieLine([book("Dune", 3, 2, 1), book("Stoner", 3, 2, 1)]),
                       "Dune and Stoner tied on points. Dune won because it was nominated first.")
        XCTAssertNil(BookVote.tieLine([book("Dune", 7, 2, 1), book("Stoner", 6, 2, 1), book("Emma", 6, 2, 0)]))
        XCTAssertNil(BookVote.tieLine([book("Dune", 0, 0, 0), book("Stoner", 0, 0, 0)]))
        XCTAssertNil(BookVote.tieLine([book("Dune", 1, 1, 1)]))
        XCTAssertNil(BookVote.tieLine([]))
    }

    func testSaysTheDayWhenTheClubsBookStarts() throws {
        func notice(_ data: String) throws -> AppNotification.Text {
            let json = #"{"id":"\#(UUID().uuidString)","kind":"club_read","data":\#(data),"read_at":null,"created_at":"2026-12-29T17:00:00Z","updated_at":"2026-12-29T17:00:00Z"}"#
            return try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8)).text()
        }
        let started = try notice(#"{"club_name":"Inklings","book_title":"Dune","status":"current","from_vote":false,"finish_by":"2027-01-31"}"#)
        XCTAssertEqual(started.title, "Inklings is now reading Dune")
        XCTAssertEqual(started.body, "Finish by January 31")
        XCTAssertNil(try notice(#"{"club_name":"Inklings","book_title":"Dune","status":"upcoming","from_vote":true,"finish_by":null}"#).body)
    }

    func testSaysAnAdminTookYourBookOut() throws {
        func notice(_ kind: String, _ data: String) throws -> AppNotification {
            let row = """
            {"id":"00000000-0000-4000-8000-000000000001","kind":"\(kind)","club_id":"00000000-0000-4000-8000-000000000002","subject_id":null,
             "data":\(data),"created_at":"2026-12-27T12:00:00Z","updated_at":"2026-12-27T12:00:00Z","read_at":null}
            """
            return try JSONDecoder().decode(AppNotification.self, from: Data(row.utf8))
        }
        let who = #""actor_name":"Robin","club_name":"Early Birds","book_title":"Glass Harbor","round_title":"Spring pick""#
        let open = try notice("nomination_removed", "{\(who),\"round_status\":\"nominating\"}")
        XCTAssertEqual(open.text().title, "Robin removed Glass Harbor from the vote in Early Birds")
        XCTAssertEqual(open.text().body, "You can nominate another book.")
        XCTAssertEqual(try notice("nomination_removed", "{\(who),\"round_status\":\"voting\"}").text().body, "Spring pick")
        XCTAssertEqual(try notice("round_nominating", "{\"club_name\":\"Early Birds\",\"reopened\":true}").text().title, "Nominations are open again in Early Birds")
    }
}
