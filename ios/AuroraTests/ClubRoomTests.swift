import XCTest
@testable import Aurora

/// The club's room: the same cases as src/domain/club-room.test.ts.
final class ClubRoomTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()

    private func book(_ title: String) -> SpaceBook { SpaceBook(id: UUID(), title: title, authors: [], coverUrl: nil) }
    private func shared(_ title: String, _ readers: [UUID]) -> ClubRoom.Shared { .init(book: book(title), readers: readers) }
    private func look(_ ink: Bookplate.Ink) -> ClubLook {
        var plate = Bookplate.sample
        plate.ink = ink
        return ClubLook(emblem: plate, motto: "")
    }

    // MARK: How the room is decorated

    private func roomLook(_ json: String) throws -> RoomLook { try JSONDecoder().decode(RoomLook.self, from: Data(json.utf8)) }

    func testTheRoomStartsOnGlassWithACandleAndAPlant() throws {
        XCTAssertEqual(RoomLook(), RoomLook(shelf: .glass, keepsakes: [.candle, .plant]))
        for json in ["{}", #"{"room_shelf": null, "room_keepsakes": null}"#, #"{"room_shelf": "marble", "room_keepsakes": "candle"}"#] {
            XCTAssertEqual(try roomLook(json), RoomLook())
        }
    }

    func testTheRoomReadsWhatIsStoredAndDropsWhatItCantDraw() throws {
        XCTAssertEqual(try roomLook(#"{"room_shelf": "oak", "room_keepsakes": ["trophy", "spaceship", "trophy", "mug", "plant"]}"#), RoomLook(shelf: .oak, keepsakes: [.trophy, .mug]))
        // A shelf with nothing on it is a choice too. "none" isn't: a room has a shelf.
        XCTAssertEqual(try roomLook(#"{"room_shelf": "none", "room_keepsakes": []}"#), RoomLook(shelf: .glass, keepsakes: []))
    }

    func testKeepsakesToPutOut() {
        XCTAssertEqual(RoomLook.choices(earned: [], out: []), [.plant, .candle])
        XCTAssertEqual(Set(RoomLook.choices(earned: [.mug], out: [.trophy])), [.plant, .candle, .mug, .trophy])
        XCTAssertEqual(RoomLook.toggling(.candle, in: [.candle, .plant]), [.plant])
        XCTAssertEqual(RoomLook.toggling(.mug, in: [.plant]), [.plant, .mug])
        XCTAssertEqual(RoomLook.toggling(.mug, in: [.candle, .plant]), [.plant, .mug])
    }

    // MARK: The club's color

    func testTheClubsColorIsItsOwnElseItsEmblems() throws {
        var picked = look(.forest)
        picked.color = "#c1fffe"
        XCTAssertEqual(ClubRoom.theme(picked)?.backdropColor, "#c1fffe")
        XCTAssertEqual(ClubRoom.theme(ClubLook(emblem: nil, motto: "", color: "#c1fffe"))?.backdropColor, "#c1fffe")
        XCTAssertNil(ClubRoom.theme(.empty))
        XCTAssertNil(ClubRoom.theme(ClubLook(emblem: nil, motto: "Hi")))
        for ink in Bookplate.Ink.allCases {
            let theme = try XCTUnwrap(ClubRoom.theme(look(ink)))
            // The color itself, in Night and in Paper (Connor's pick, 2026-12-24).
            XCTAssertEqual(AppTheme.pagePlain(theme, .night).bg, ink.hex)
            XCTAssertEqual(AppTheme.pagePlain(theme, .paper).bg, ink.hex)
        }
    }

    // MARK: What the club has read

    private func room() throws -> ClubRoom {
        try JSONDecoder().decode(ClubRoom.self, from: Data("""
        {"since": "2026-12-10T15:00:00Z", "founder": "\(a)", "books_read": 87,
         "members": [{"id": "\(a)", "this_year": 12, "all_time": "40"}, {"id": null}, {"id": "\(b)", "this_year": -1}],
         "shared_count": 19,
         "shared": [
           {"id": "\(c)", "title": "Dune", "authors": ["Frank Herbert"], "cover_url": null, "readers": ["\(a)", "\(b)", 7]},
           {"id": "\(d)", "title": "Alone", "authors": [], "cover_url": null, "readers": ["\(a)"]},
           "nonsense"]}
        """.utf8))
    }

    func testReadsClubRoom() throws {
        // Someone who isn't in the club.
        XCTAssertNil(try? JSONDecoder().decode(ClubRoom.self, from: Data("null".utf8)))
        XCTAssertNil(try? JSONDecoder().decode(ClubRoom.self, from: Data(#"{"books_read": 3}"#.utf8)))
        let room = try room()
        XCTAssertEqual(room.founder, a)
        XCTAssertEqual(room.booksRead, 87)
        XCTAssertEqual(room.sharedCount, 19)
        XCTAssertEqual(room.members, [a: .init(thisYear: 12, allTime: 40), b: .init(thisYear: 0, allTime: 0)])
        // A book only one of them has read isn't in common.
        XCTAssertEqual(room.shared.map(\.book.title), ["Dune"])
        XCTAssertEqual(room.shared.first?.readers, [a, b])
    }

    func testStatsCountDaysInYourTimeZoneAndLeaveOutWhatIsStillZero() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let now = try XCTUnwrap(Timestamp.date("2026-12-27T18:00:00Z"))
        var room = try room()
        XCTAssertEqual(room.stats(now: now, zone: zone), [
            BigNumber(value: 87, label: "books read"), BigNumber(value: 19, label: "in common"), BigNumber(value: 17, label: "days together"),
        ])
        // The club's own books come first.
        XCTAssertEqual(room.stats(clubBooks: 1, now: now, zone: zone).first, BigNumber(value: 1, label: "club book done"))
        XCTAssertEqual(room.stats(clubBooks: 12, now: now, zone: zone).first, BigNumber(value: 12, label: "club books done"))
        room.booksRead = 1
        room.sharedCount = 0
        room.since = "2026-12-27T15:00:00Z"
        XCTAssertEqual(room.stats(now: now, zone: zone), [BigNumber(value: 1, label: "book read"), BigNumber(value: 1, label: "day together")])
    }

    func testTheShelfHoldsOnlyWhatTheClubReadTogetherLatestFirst() {
        let now = book("Now"), last = book("Last"), older = book("Older"), third = book("Third"), fourth = book("Fourth")
        XCTAssertEqual(ClubRoom.shelf(current: now, finished: []), .init())
        XCTAssertEqual(ClubRoom.shelf(current: now, finished: [last]), .init(last: last))
        XCTAssertEqual(ClubRoom.shelf(current: nil, finished: [last, older, third, fourth]), .init(last: last, others: [older, third]))
    }

    func testTheShelfLeavesOutTheBookOnTopOfThePageInAnyEdition() {
        let older = book("Older")
        // A book read again: the one finished before it stands there.
        XCTAssertEqual(ClubRoom.shelf(current: book("Dune"), finished: [book("Dune"), older, book("OLDER!")]), .init(last: older))
    }

    func testTheFavoriteAlwaysHasAPlaceOnTheShelf() {
        let one = book("One"), two = book("Two"), three = book("Three"), four = book("Four")
        XCTAssertEqual(ClubRoom.shelf(current: nil, finished: [one, two, three, four], favorite: four.id), .init(last: one, others: [two, four]))
        XCTAssertEqual(ClubRoom.shelf(current: nil, finished: [one, two, three, four], favorite: two.id), .init(last: one, others: [two, three]))
        // Being read again, it's at the top of the page.
        XCTAssertEqual(ClubRoom.shelf(current: four, finished: [one, four], favorite: four.id), .init(last: one))
    }

    // MARK: Books from before Book Worms

    func testWhenTheClubReadABookIsAsMuchAsAnyoneRemembers() {
        XCTAssertEqual(ClubPastBooks.When(year: 2024, month: 3).text(), "Mar 2024")
        XCTAssertEqual(ClubPastBooks.When(year: 2024, month: 3).text(long: true), "March 2024")
        XCTAssertEqual(ClubPastBooks.When(year: 2024).text(), "2024")
        XCTAssertNil(ClubPastBooks.When().text())
        // Never a month that hasn't come.
        XCTAssertEqual(ClubPastBooks.years(today: "2027-01-01").prefix(2), [2027, 2026])
        XCTAssertEqual(ClubPastBooks.months(of: 2027, today: "2027-02-10"), [1, 2])
        XCTAssertEqual(ClubPastBooks.months(of: 2026, today: "2027-02-10").count, 12)
    }

    func testIdeasAreBooksSeveralMembersReadThatTheClubDoesNotHave() {
        let dune = shared("Dune", [a, b]), emma = shared("Emma", [a, b, c]), other = shared("Other", [a, b])
        XCTAssertEqual(ClubPastBooks.ideas([dune, emma, other], has: [book("DUNE!"), other.book]), [emma])
        XCTAssertEqual(ClubPastBooks.ideas((0 ..< 30).map { shared("Book \($0)", [a, b]) }, has: []).count, ClubPastBooks.mostIdeas)
        XCTAssertEqual(ClubPastBooks.readBy(2), "Two of you have read it")
        XCTAssertEqual(ClubPastBooks.readBy(4), "4 of you have read it")
        XCTAssertEqual(ClubPastBooks.add(2), "Add 2 books")
    }

    func testAClubBookFromBeforeTheShelfHadDatesStillReads() throws {
        let json = #"{"id": "00000000-0000-0000-0000-000000000001", "status": "finished", "book_id": "00000000-0000-0000-0000-000000000002", "finish_by": null, "book": {"id": "00000000-0000-0000-0000-000000000002", "title": "Emma", "authors": [], "cover_url": null}}"#
        let old = try JSONDecoder().decode(ClubBook.self, from: Data(json.utf8))
        XCTAssertEqual(old.when, ClubPastBooks.When())
        XCTAssertNil(old.isFavorite)
    }

    func testTitleKey() {
        XCTAssertEqual(ClubRoom.titleKey("Carl’s Doomsday Scenario"), ClubRoom.titleKey("Carl's Doomsday  Scenario"))
        XCTAssertEqual(ClubRoom.titleKey("Les Misérables!"), "les miserables")
        XCTAssertEqual(ClubRoom.titleKey("7½ Deaths"), ClubRoom.titleKey("7 1/2 Deaths"))
        XCTAssertEqual(ClubRoom.titleKey("Пикник на обочине"), "пикник на обочине")
    }

    func testPortraits() {
        func check(_ seals: Int, _ members: Int, _ shows: (Int, Int, Int), line: UInt = #line) {
            let shown = ClubRoom.portraits(seals: Array(0 ..< seals), members: Array(0 ..< members))
            XCTAssertEqual(shown.seals, Array(0 ..< shows.0), line: line)
            XCTAssertEqual(shown.members, Array(0 ..< shows.1), line: line)
            XCTAssertEqual(shown.more, shows.2, line: line)
        }
        check(0, 2, (0, 2, 0))
        check(3, 4, (2, 4, 0))
        check(3, 5, (2, 3, 2))
        check(0, 9, (0, 5, 4))
    }

    func testWhoSharesTheMostReadBook() {
        let four = shared("Dune", [a, b, c, d])
        XCTAssertEqual(ClubRoom.sharedLine([four], members: 4)?.text, "All four of you have read")
        XCTAssertEqual(ClubRoom.sharedLine([four], members: 4)?.book, four.book)
        XCTAssertEqual(ClubRoom.sharedLine([four], members: 6)?.text, "Four of you have read")
        XCTAssertEqual(ClubRoom.sharedLine([shared("Dune", [a, b])], members: 2)?.text, "Both of you have read")
        XCTAssertNil(ClubRoom.sharedLine([shared("Dune", [a, b])], members: 5))
        XCTAssertNil(ClubRoom.sharedLine([], members: 3))
        XCTAssertEqual(ClubRoom.sharedLine([shared("Dune", (0 ..< 12).map { _ in UUID() })], members: 20)?.text, "12 of you have read")
        XCTAssertEqual(ClubRoom.sharedReaders(["Ana", "Sam", "Leo"]), "Ana, Sam and Leo")
        XCTAssertEqual(ClubRoom.sharedReaders([]), "members")
        XCTAssertNotEqual(ClubRoom.sharedEmpty(members: 1), ClubRoom.sharedEmpty(members: 3))
    }

    // MARK: Members and trophies

    func testMemberLine() {
        let joined = "2026-12-10T15:00:00Z"
        let reading = ClubRoom.Reading(thisYear: 11, allTime: 40)
        func line(_ current: String?, _ place: (Double, Bool)?, _ reading: ClubRoom.Reading?) -> String {
            ClubRoom.memberLine(current: current, place: place.map { ($0.0, $0.1) }, reading: reading, joinedAt: joined)
        }
        XCTAssertEqual(line("Dune", (100, true), reading), "Finished Dune")
        // A place in a book rounds down.
        XCTAssertEqual(line("Dune", (44.9, false), reading), "At 44%")
        XCTAssertEqual(line("Dune", (0, false), reading), "11 books this year")
        XCTAssertEqual(line(nil, (44, false), .init(thisYear: 0, allTime: 1)), "1 book read")
        XCTAssertEqual(line(nil, nil, nil), "Joined December 2026")
    }

    func testMemberBadge() {
        var titles = ClubSuperlatives(enabled: true, canEdit: false, members: 4, titles: [.init(key: .talker, amount: 9, holders: [a])])
        XCTAssertEqual(ClubRoom.memberBadge(a, role: .owner, founder: a, superlatives: titles), "Conversation starter")
        XCTAssertEqual(ClubRoom.memberBadge(b, role: .owner, founder: a, superlatives: titles), "Owner")
        XCTAssertEqual(ClubRoom.memberBadge(b, role: .admin, founder: a, superlatives: titles), "Admin")
        XCTAssertNil(ClubRoom.memberBadge(b, role: .member, founder: a, superlatives: titles))
        titles.enabled = false
        XCTAssertEqual(ClubRoom.memberBadge(a, role: .owner, founder: a, superlatives: titles), "Founder")
    }

    func testNextTrophy() {
        XCTAssertNil(ClubRoom.nextTrophy([]))
        XCTAssertEqual(ClubRoom.nextTrophy([QuestRow(kind: "pages", month: "2026-12-01", target: 900, progress: 0, participants: 0)]), "Next: read 900 pages together in December")
    }

    // MARK: The club card

    func testClubCardPicture() {
        let club = UUID()
        let request = ShareCard.Request(.clubCard(clubId: club, clubName: "Early Birds"))
        XCTAssertEqual(request.payload["kind"], "club_card")
        XCTAssertEqual(request.payload["clubId"], club.uuidString.lowercased())
        XCTAssertNotNil(request.payload["tz"])
        XCTAssertEqual(request.fileName, "early-birds-club-card.png")
        XCTAssertEqual(request.accessibilityLabel, "Early Birds' club card, on a picture to share")
        // It names nobody, and carries no link to the club.
        XCTAssertNil(request.link)
    }
}
