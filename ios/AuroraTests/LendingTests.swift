import XCTest
@testable import Aurora

/// The same cases as src/domain/lending.test.ts.
final class LendingTests: XCTestCase {
    /// The same words and links as the loan kinds in src/domain/notifications.ts.
    func testNotificationsReadLikeTheWebsite() throws {
        let book = "7F0C7A6E-0D0F-4D5A-9F2E-0A4B1C2D3E4F"
        func note(_ kind: String, _ more: String = "") throws -> AppNotification {
            let json = #"{"id":"6f0c7a6e-0d0f-4d5a-9f2e-0a4b1c2d3e4f","kind":"\#(kind)","club_id":null,"created_at":"2026-12-26T13:00:00Z","updated_at":"2026-12-26T13:00:00Z","read_at":null,"data":{"actor_name":"Priya Nair","book_title":"The Lantern Coast"\#(more)}}"#
            return try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
        }
        let withBook = #","book_id":"\#(book)","due_on":"2027-01-09""#
        XCTAssertEqual(try note("loan_request").text(), .init(title: "Priya Nair would like to borrow The Lantern Coast", body: "Say yes when you're ready to hand it over."))
        XCTAssertEqual(try note("loan_request", #","snippet":"No rush""#).text().body, "“No rush”")
        XCTAssertEqual(try note("loan_lent", withBook).text(), .init(title: "Priya Nair is lending you The Lantern Coast", body: "It goes back by January 9."))
        XCTAssertEqual(try note("loan_lent").text().body, "There's no return date.")
        XCTAssertEqual(try note("loan_asked_back").text(), .init(title: "Priya Nair would like The Lantern Coast back", body: "Give it back when you next see each other."))
        XCTAssertEqual(try note("loan_due", withBook).text(), .init(title: "The Lantern Coast goes back to Priya Nair soon", body: "By January 9. Still reading? You can keep it two more weeks."))
        XCTAssertEqual(try note("loan_past_due", withBook).text(), .init(title: "Priya Nair still has The Lantern Coast", body: "It was due back January 9."))
        XCTAssertEqual(try note("loan_more_time", withBook).text(), .init(title: "Priya Nair is keeping The Lantern Coast a little longer", body: "Now due back January 9. You can still ask for it back."))
        XCTAssertEqual(try note("loan_returned", #","next_name":"Leo""#).text(), .init(title: "Priya Nair gave The Lantern Coast back", body: "Leo is next on the waitlist."))
        XCTAssertEqual(try note("loan_request", withBook).destination, .book(try XCTUnwrap(UUID(uuidString: book))))
        // Without its book: your own Lending shelf, or your friends'.
        XCTAssertEqual(try note("loan_returned").destination, .myLending)
        XCTAssertEqual(try note("loan_due").destination, .lending)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends/lending"), .lending)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends/lending/\(book)"), .borrow(try XCTUnwrap(UUID(uuidString: book))))
        XCTAssertEqual(AppNotification.destination(forPath: "/shelf?shelf=lending"), .myLending)
        XCTAssertNil(AppNotification.destination(forPath: "/shelf"))
    }

    private let today = "2026-12-26"
    private let priya = Person(id: UUID(), username: "priya", displayName: "Priya Nair", avatarUrl: nil)
    private let leo = Person(id: UUID(), username: "leo", displayName: "Leo Park", avatarUrl: nil)
    private let ana = Person(id: UUID(), username: "ana", displayName: "Ana Ruiz", avatarUrl: nil)
    private let book = SpaceBook(id: UUID(), title: "The Paper Comet", authors: ["Bea Strand"], coverUrl: nil)

    private func mine(id: UUID = UUID(), kept: Bool = false, loan: MyCopy.Loan? = nil, waiting: [LoanRequest] = []) -> MyCopy {
        MyCopy(userBookId: id, book: book, kept: kept, loan: loan, waiting: waiting)
    }
    private func out(due: String? = "2027-01-09", percent: Double? = 34) -> MyCopy.Loan {
        MyCopy.Loan(id: UUID(), person: priya, dueOn: due, percent: percent)
    }
    private func asked(_ who: Person? = nil) -> LoanRequest { LoanRequest(id: UUID(), person: who ?? leo) }
    private func held(id: UUID = UUID(), status: Borrowing.Status = .lent, due: String? = "2027-01-09", askedBack: Bool = false, backNote: String? = nil, note: String? = nil, myBookId: UUID? = nil) -> Borrowing {
        Borrowing(id: id, status: status, userBookId: UUID(), owner: priya, book: book, myBookId: myBookId, dueOn: due, askedBack: askedBack, askBackNote: backNote, note: note)
    }
    private func aCopy(id: UUID = UUID(), owner: Person? = nil, state: FriendCopy.State = .home, due: String? = nil, withMe: Bool = false, holder: Person? = nil,
                      percent: Double? = nil, waiting: [FriendCopy.Waiting] = [], asked: Bool = false, notNow: Bool = false) -> FriendCopy {
        FriendCopy(userBookId: id, owner: owner ?? leo, book: book, state: state, dueOn: due, withMe: withMe, holder: holder, percent: percent, waiting: waiting,
                   myRequest: asked ? UUID() : nil, notNow: notNow)
    }

    func testDaysAndPlaces() {
        XCTAssertEqual(Lending.day("2027-01-09", today: today), "Jan 9")
        XCTAssertEqual(Lending.day("2027-09-09", today: today), "Sep 9, 2027")
        XCTAssertEqual([1, 2, 3, 4, 11, 12, 13, 21, 102, 113].map(Competition.ordinal), ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "102nd", "113th"])
        XCTAssertEqual(["2027-01-09", "2026-12-20", nil].map { Lending.dueLine($0, today: today) }, ["Due back Jan 9", "Was due Dec 20", "No return date"])
        XCTAssertEqual([14, 28, nil].map(Lending.time), ["2 weeks each", "4 weeks each", "No return date"])
    }

    func testYourCopysRow() {
        XCTAssertEqual(Lending.rowValue(nil), "Off")
        XCTAssertEqual(Lending.rowValue(mine()), "Friends can borrow it")
        XCTAssertEqual(Lending.rowValue(mine(waiting: [asked()])), "Leo asked")
        XCTAssertEqual(Lending.rowValue(mine(waiting: [asked(), asked(ana)])), "2 waiting")
        XCTAssertEqual(Lending.rowValue(mine(loan: out(), waiting: [asked()])), "With Priya")
        XCTAssertEqual(Lending.rowValue(mine(kept: true, waiting: [asked()])), "Yours for now")
    }

    func testTheMenuBehindABook() {
        func menu(_ copy: MyCopy?, status: String = "finished", format: String? = "physical", borrowed: Bool = false) -> Lending.MenuChoice? {
            Lending.menuChoice(copy, status: status, format: format, borrowed: borrowed)
        }
        XCTAssertEqual(menu(nil), .init(on: false, value: "Off"))
        XCTAssertEqual(menu(mine(waiting: [asked()])), .init(on: true, value: "Leo asked"))
        XCTAssertEqual(menu(mine(loan: out())), .init(on: true, value: "With Priya"))
        // A friend's copy isn't yours to lend on; your own of the same book still is.
        XCTAssertNil(menu(nil, borrowed: true))
        XCTAssertEqual(menu(mine(), borrowed: true)?.on, true)
        // Only a paper copy you have, or one already on the lending shelf.
        for (status, format) in [("want_to_read", "physical"), ("finished", "ebook"), ("reading", "audiobook")] {
            XCTAssertNil(menu(nil, status: status, format: format), "\(status) \(format)")
            XCTAssertEqual(menu(mine(), status: status, format: format)?.on, true, "\(status) \(format)")
        }
        for (status, format) in [("reading", "physical"), ("did_not_finish", "physical"), ("finished", nil)] as [(String, String?)] {
            XCTAssertEqual(menu(nil, status: status, format: format), .init(on: false, value: "Off"), status)
        }
    }

    func testHowFarTheyAreOnlyWhenItMaySay() {
        XCTAssertEqual(
            [(priya, 34), (priya, 100), (priya, 0), (priya, nil), (nil, nil)].map { (who: Person?, percent: Double?) in Lending.holderLine(who, percent: percent) },
            ["Priya is 34% in", "Priya finished it", "Priya has it", "Priya has it", "A friend has it"]
        )
    }

    func testYourLendingShelfsLabels() {
        XCTAssertEqual(Lending.label(mine(loan: out()), today: today).words, "With Priya, 34%")
        XCTAssertEqual(Lending.label(mine(loan: out(percent: nil)), today: today).words, "Back Jan 9")
        XCTAssertEqual(Lending.label(mine(loan: out(due: nil, percent: nil)), today: today).words, "With Priya")
        XCTAssertEqual(Lending.label(mine(waiting: [asked()]), today: today).words, "1 waiting")
        XCTAssertEqual(Lending.label(mine(), today: today).words, "At home")
        XCTAssertEqual(Lending.label(mine(loan: out()), today: today).who, priya)
    }

    func testABookYouBorrowed() {
        XCTAssertEqual(Lending.borrowedLine(held(note: "Signed"), today: today).title, "Borrowed from Priya")
        XCTAssertEqual(Lending.borrowedLine(held(note: "Signed"), today: today).detail, "Goes back by Jan 9 · “Signed”")
        XCTAssertNil(Lending.borrowedLine(held(due: nil), today: today).detail)
        XCTAssertEqual(Lending.borrowedLine(held(due: "2026-12-20"), today: today).detail, "Was due Dec 20")
        XCTAssertEqual(Lending.borrowedLine(held(askedBack: true, backNote: "No rush"), today: today).title, "Priya asked for it back")
        XCTAssertEqual(Lending.borrowedLine(held(askedBack: true, backNote: "No rush"), today: today).detail, "“No rush”")
        XCTAssertEqual(
            [held(), held(due: "2026-12-20"), held(askedBack: true), held(due: nil)].map { Lending.label($0, today: today).words },
            ["By Jan 9", "Was due Dec 20", "Asked back", "Priya"]
        )
    }

    func testMoreTimeInTheLastWeekUnlessItsOwnerNeedsIt() {
        XCTAssertTrue(Lending.canHaveMoreTime(held(due: "2027-01-02"), today: today))
        XCTAssertFalse(Lending.canHaveMoreTime(held(due: "2027-01-03"), today: today))
        XCTAssertFalse(Lending.canHaveMoreTime(held(due: "2026-12-28", askedBack: true), today: today))
        XCTAssertFalse(Lending.canHaveMoreTime(held(due: nil), today: today))
    }

    func testAFriendsCopyAsAnOffer() {
        func offer(_ c: FriendCopy) -> [String] {
            let o = Lending.offer(c, today: today)
            return [o.title, o.detail, o.action.rawValue]
        }
        XCTAssertEqual(offer(aCopy()), ["Borrow Leo's copy", "At home now", "Ask"])
        XCTAssertEqual(offer(aCopy(waiting: [.init(person: ana)])), ["Borrow Leo's copy", "At home now · 1 waiting", "Join waitlist"])
        XCTAssertEqual(offer(aCopy(state: .out, due: "2027-01-06", holder: priya, percent: 62)), ["Borrow Leo's copy", "Priya is 62% in, due back Jan 6", "Join waitlist"])
        XCTAssertEqual(offer(aCopy(state: .out, due: "2026-12-01"))[1], "A friend has it")
        XCTAssertEqual(offer(aCopy(state: .kept))[1], "Leo is keeping it for now")
        XCTAssertEqual(offer(aCopy(waiting: [.init(me: true)], asked: true)), ["You asked for Leo's copy", "Waiting for Leo to say yes", "Open"])
        XCTAssertEqual(offer(aCopy(state: .out, waiting: [.init(), .init(me: true)], asked: true))[1], "You're 2nd on the waitlist")
        XCTAssertEqual(offer(aCopy(notNow: true))[2], "See")
        XCTAssertEqual(offer(aCopy(state: .out, due: "2027-01-09", withMe: true)), ["You have Leo's copy", "Due back Jan 9", "Open"])
    }

    func testWhoHasItAtTheTopOfTheWaitlist() {
        XCTAssertNil(Lending.now(aCopy(), today: today))
        let priyas = Lending.now(aCopy(state: .out, due: "2027-01-06", holder: priya, percent: 62), today: today)
        XCTAssertEqual([priyas?.title, priyas?.detail], ["Priya has it now", "62% in, due back Jan 6"])
        XCTAssertEqual(priyas?.person, priya)
        let someones = Lending.now(aCopy(state: .out, due: "2027-01-06"), today: today)
        XCTAssertEqual([someones?.title, someones?.detail], ["A friend has it now", "Due back Jan 6"])
        XCTAssertEqual(Lending.now(aCopy(state: .kept), today: today)?.title, "Leo has it now")
    }

    func testAFriendsCopysLabel() {
        func say(_ c: FriendCopy) -> [String?] {
            let label = Lending.label(c, today: today)
            return [label.words, label.who?.displayName]
        }
        XCTAssertEqual(say(aCopy()), ["Leo", "Leo Park"])
        XCTAssertEqual(say(aCopy(state: .out, holder: priya)), ["With Priya", "Priya Nair"])
        XCTAssertEqual(say(aCopy(state: .out, due: "2027-01-06")), ["Back Jan 6", nil])
        XCTAssertEqual(say(aCopy(state: .out)), ["Lent out", nil])
        XCTAssertEqual(say(aCopy(state: .kept)), ["With Leo", "Leo Park"])
        XCTAssertEqual(say(aCopy(waiting: [.init(me: true)], asked: true)), ["You asked", "Leo Park"])
        XCTAssertEqual(say(aCopy(state: .out, waiting: [.init(), .init(me: true)], asked: true)), ["You're 2nd", "Leo Park"])
        XCTAssertEqual(say(aCopy(state: .out, withMe: true)), ["With you", nil])
    }

    func testWhatYouCanAskForStandsFirst() {
        let a = aCopy(), b = aCopy(state: .out), c = aCopy(state: .out, asked: true), d = aCopy(state: .out, withMe: true)
        let shelves = Lending.shelves([b, a, c, d])
        XCTAssertEqual(shelves.map(\.title), ["Ask to borrow", "Lent out"])
        XCTAssertEqual(shelves.map { $0.copies.map(\.id) }, [[a.id], [d.id, c.id, b.id]])
        XCTAssertTrue(Lending.shelves([]).isEmpty)
        let friends = Lending.friends([aCopy(), aCopy(owner: ana), aCopy()])
        XCTAssertEqual(friends.map(\.person.username), ["ana", "leo"])
        XCTAssertEqual(friends.map(\.count), [1, 2])
        XCTAssertEqual([[], [a, b], [b]].map { Lending.friendsRow($0).detail }, ["Borrow paper books and comics", "1 you can borrow now", "1 lent out, with a waitlist"])
    }

    func testTheLibrarysOwnShelvesOnlyWhileTheyHoldSomething() {
        let (c1, c4, e1, b1) = (UUID(), UUID(), UUID(), UUID())
        let entries = [(id: c1, bookId: UUID()), (id: c4, bookId: UUID()), (id: e1, bookId: b1)]
        XCTAssertTrue(Lending.loanShelves(lending: [], borrowing: [], entries: entries, today: today).isEmpty)
        XCTAssertTrue(Lending.loanShelves(lending: [mine()], borrowing: [held(status: .asked, myBookId: b1)], entries: entries, today: today).isEmpty)
        let shelves = Lending.loanShelves(lending: [mine(id: c1, loan: out()), mine(id: c4)], borrowing: [held(myBookId: b1)], entries: entries, today: today)
        XCTAssertEqual(shelves.map(\.name), ["Lending", "Borrowed"])
        XCTAssertEqual(shelves[0].groups, [.init(id: "loan-out", title: "With friends", entryIds: [c1]), .init(id: "loan-home", title: "At home", entryIds: [c4])])
        XCTAssertEqual(shelves[1].groups, [.init(id: "loan-with-me", title: "From friends", entryIds: [e1])])
        XCTAssertEqual(shelves[1].labels[e1]?.words, "By Jan 9")
    }

    func testForYou() {
        let first = asked(), far = held(), soon = held(due: "2026-12-29"), back = held(askedBack: true)
        let items = Lending.inbox(
            lending: [mine(waiting: [first, asked(ana)]), mine(loan: out(), waiting: [asked()]), mine(kept: true, waiting: [asked()])],
            borrowing: [far, soon, back, held(status: .asked, due: nil)],
            today: today
        )
        XCTAssertEqual(items.map(\.id), [first.id, soon.id, back.id])
        XCTAssertEqual(Lending.requestLine(first, more: 1), "Leo would like to borrow it, and 1 more waiting")
        XCTAssertEqual(
            [soon, held(due: "2026-12-20"), back].map { Lending.returnLine($0, today: today) },
            ["Goes back to Priya by Dec 29", "Was due back to Priya Dec 20", "Priya asked for it back"]
        )
    }

    func testReadsWhatItKnowsAndDropsWhatItCantDraw() throws {
        func rows<T: Decodable>(_ json: String) throws -> [T] {
            try JSONDecoder().decode([Lossy<T>].self, from: Data(json.utf8)).compactMap(\.value)
        }
        let id = "00000000-0000-0000-0000-000000000001"
        let someone = #"{"id":"\#(id)","username":"leo","display_name":"Leo Park","avatar_url":null}"#
        let title = #"{"id":"\#(id)","title":"The Paper Comet","authors":["Bea Strand"],"cover_url":null,"comic":true}"#
        let theirs: [FriendCopy] = try rows("""
        [{"user_book_id":"\(id)","book":\(title),"owner":\(someone),"state":"weird","percent":34.00,"due_on":"2027-01-09","waiting":[{"person":null,"me":true,"asked_at":"2026-12-24T10:00:00Z"}]},
         {"user_book_id":"\(id)","book":\(title),"owner":null,"state":"home"}, null]
        """)
        XCTAssertEqual(theirs.count, 1)
        XCTAssertEqual(theirs[0].state, .home)
        XCTAssertEqual(theirs[0].percent, 34)
        XCTAssertEqual(theirs[0].dueOn, "2027-01-09")
        XCTAssertEqual(theirs[0].place, 1)
        let yours: [MyCopy] = try rows(#"[{"user_book_id":"\#(id)","book":\#(title),"on":true,"remind_days":null,"loan":{"id":"\#(id)","person":null,"percent":null},"waiting":"x"}]"#)
        XCTAssertEqual(yours.count, 1)
        XCTAssertNil(yours[0].remindDays)
        XCTAssertNotNil(yours[0].loan)
        XCTAssertTrue(yours[0].waiting.isEmpty)
        let borrowed: [Borrowing] = try rows(#"[{"id":"\#(id)","user_book_id":"\#(id)","status":"lent","book":\#(title)},{"id":"\#(id)","user_book_id":"\#(id)","status":"returned","book":\#(title)}]"#)
        XCTAssertEqual(borrowed.count, 1)
        let free: [FreeToShareBook] = try rows(#"[{"id":"\#(id)","title":"Emma","authors":[],"cover_url":null,"ebook":true,"audiobook":true,"mine":false}]"#)
        XCTAssertEqual(free.map(\.formats), ["Ebook and audiobook"])
    }

    func testSaysTheDatabasesOwnReasonAndNothingTechnical() {
        XCTAssertEqual(Lending.problem(message: "loan_out", hint: "Someone has it now. Mark it as back first."), "Someone has it now. Mark it as back first.")
        XCTAssertEqual(Lending.problem(message: "loan_not_yours", hint: nil), "That didn't go through. Try again.")
        XCTAssertEqual(Lending.problem(message: "duplicate key", hint: "secret"), "That didn't go through. Try again.")
    }
}
