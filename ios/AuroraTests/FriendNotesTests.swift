import XCTest
@testable import Aurora

/// Mirrors src/domain/friend-notes.test.ts.
final class FriendNotesTests: XCTestCase {
    private let me = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    private let sam = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    private let jo = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    private let book = SpaceBook(id: UUID(uuidString: "00000000-0000-4000-8000-00000000000b")!, title: "Piranesi", authors: ["Susanna Clarke"], coverUrl: nil)

    private func person(_ id: UUID, _ name: String) -> Person {
        Person(id: id, username: name.lowercased().replacingOccurrences(of: " ", with: ""), displayName: name, avatarUrl: nil)
    }

    private func read(_ json: String) throws -> BuddyRead {
        try JSONDecoder().decode(BuddyRead.self, from: Data(json.utf8))
    }

    private var buddyJSON: String {
        #"""
        {"id":"00000000-0000-4000-8000-0000000000aa","created_at":"2026-12-15T10:00:00+00:00","ended":false,"my_status":"joined","invited_by":null,
         "book":{"id":"00000000-0000-4000-8000-00000000000b","title":"Piranesi","authors":["Susanna Clarke"],"cover_url":null},
         "members":[
           {"id":"00000000-0000-4000-8000-000000000001","username":"connor","display_name":"Connor A","avatar_url":null,"status":"joined","percent":48},
           {"id":"00000000-0000-4000-8000-000000000002","username":"sam","display_name":"Sam Rivers","avatar_url":null,"status":"joined","percent":63.5},
           {"id":"00000000-0000-4000-8000-000000000003","username":"jo","display_name":"Jo Park","avatar_url":null,"status":"invited","percent":null}]}
        """#
    }

    func testReadsABuddyRead() throws {
        let r = try read(buddyJSON)
        XCTAssertTrue(r.joined)
        XCTAssertEqual(r.book.title, "Piranesi")
        XCTAssertEqual(r.members.map(\.status), ["joined", "joined", "invited"])
        XCTAssertEqual(r.members[1].percent, 63.5)
        XCTAssertNil(r.members[2].percent)
        XCTAssertEqual(FriendNoteCopy.buddySummary(r, viewerId: me), "With Sam and Jo")
        XCTAssertEqual(FriendNoteCopy.standings(r).map(\.username), ["sam", "connor", "jo"])
    }

    func testReadsDatesWeeksRolesAndHiddenRatings() throws {
        let r = try read(#"""
        {"id":"00000000-0000-4000-8000-0000000000aa","ended":false,"my_status":"joined","my_role":"cohost",
         "starts_on":"2027-01-05","ends_on":"2027-01-18",
         "book":{"id":"00000000-0000-4000-8000-00000000000b","title":"Piranesi","authors":[],"cover_url":null},
         "weeks":[{"idx":0,"label":"Chapters 1–9","to_percent":50.00,"starts_on":"2027-01-05","ends_on":"2027-01-11"},
                  {"idx":1,"label":"Chapters 10–19","to_percent":100,"starts_on":"2027-01-12","ends_on":"2027-01-18"}],
         "members":[
           {"id":"00000000-0000-4000-8000-000000000002","username":"sam","display_name":"Sam Rivers","avatar_url":null,"status":"joined","role":"host","percent":100,"rated":true,"rating":null},
           {"id":"00000000-0000-4000-8000-000000000001","username":"connor","display_name":"Connor A","avatar_url":null,"status":"joined","role":"cohost","percent":100,"rated":true,"rating":9}]}
        """#)
        XCTAssertTrue(r.isHost)
        XCTAssertEqual(r.weeks.map(\.toPercent), [50, 100])
        XCTAssertEqual(r.members[0].role, "host")
        XCTAssertNil(r.members[0].rating)
        XCTAssertTrue(r.members[0].rated)
        XCTAssertEqual(FriendNoteCopy.standing(r.members[0]), "Finished")
        XCTAssertEqual(FriendNoteCopy.standing(r.members[1]), "Finished · 4.5★")
        XCTAssertEqual(FriendNoteCopy.weekLine(r, today: "2027-01-13"), "This week: Chapters 10–19")
        XCTAssertEqual(FriendNoteCopy.weekLine(r, today: "2027-01-01"), "Starts Jan 5")
        XCTAssertNil(FriendNoteCopy.weekLine(r, today: "2027-02-01"))
        // You've finished, so nothing is hidden on the book page.
        XCTAssertEqual(FriendNoteCopy.buddiesHidingReviews([r], bookId: book.id, me: me), [])
    }

    func testOlderReadsHaveNoScheduleAndHideBuddyReviewsUntilYouFinish() throws {
        let r = try read(buddyJSON)
        XCTAssertNil(r.startsOn)
        XCTAssertTrue(r.weeks.isEmpty)
        XCTAssertEqual(r.myRole, "reader")
        XCTAssertFalse(r.isHost)
        XCTAssertEqual(FriendNoteCopy.buddiesHidingReviews([r], bookId: book.id, me: me), [sam])
        XCTAssertEqual(FriendNoteCopy.error("buddy_read_full"), "A buddy read holds 20 readers. For a bigger group, start a club.")
    }

    func testAnInvitationNamesWhoAsked() throws {
        let r = try read(buddyJSON.replacingOccurrences(of: #""my_status":"joined","invited_by":null"#, with: #""my_status":"invited","invited_by":"Sam Rivers""#))
        XCTAssertFalse(r.joined)
        XCTAssertEqual(FriendNoteCopy.buddySummary(r, viewerId: me), "Sam Rivers invited you")
    }

    func testReadsANoteAndAWaitingNote() throws {
        let note = try JSONDecoder().decode(FriendNote.self, from: Data(#"""
        {"id":"00000000-0000-4000-8000-0000000000c1","kind":"spot","percent":42.5,"body":"","created_at":"2026-12-15T10:00:00+00:00","reached_at":null,"outcome":null,
         "author":{"id":"00000000-0000-4000-8000-000000000002","username":"sam","display_name":"Sam Rivers","avatar_url":null},"recipient":null,
         "book":{"id":"00000000-0000-4000-8000-00000000000b","title":"Piranesi","authors":[],"cover_url":null}}
        """#.utf8))
        XCTAssertEqual(note.kind, .spot)
        XCTAssertEqual(note.percent, 42.5)
        XCTAssertNil(note.body)
        XCTAssertEqual(note.author?.displayName, "Sam Rivers")
        XCTAssertNil(note.recipient)

        let waiting = try JSONDecoder().decode([WaitingNote].self, from: Data(#"""
        [{"id":"00000000-0000-4000-8000-0000000000c2","created_at":"2026-12-15T10:00:00+00:00","percent":71,
          "book_id":"00000000-0000-4000-8000-00000000000b","book_title":"Piranesi","book_authors":["Susanna Clarke"],"book_cover_url":null,
          "author_id":"00000000-0000-4000-8000-000000000002","author_username":"sam","author_display_name":"Sam Rivers","author_avatar_url":null}]
        """#.utf8))
        XCTAssertEqual(waiting.first?.percent, 71)
        XCTAssertEqual(waiting.first?.book.title, "Piranesi")
        XCTAssertEqual(waiting.first?.author.displayName, "Sam Rivers")
    }

    func testWordsForASpot() {
        XCTAssertEqual(FriendNoteCopy.spotLabel(0), "the start")
        XCTAssertEqual(FriendNoteCopy.spotLabel(44.6), "45%")
        XCTAssertEqual(FriendNoteCopy.spotLabel(100), "the end")
        XCTAssertEqual(FriendNoteCopy.waitingLine(45), "Opens when you reach 45%")
        XCTAssertEqual(FriendNoteCopy.waitingLine(100), "Opens when you finish")
        XCTAssertEqual(FriendNoteCopy.waitingLine(0), "Opens when you start")
    }

    func testWhatTheSenderSees() {
        let id = UUID()
        XCTAssertEqual(FriendNoteCopy.sentStatus(FriendNote(id: id, kind: .recommend), firstName: "Sam"), "Sent")
        XCTAssertEqual(FriendNoteCopy.sentStatus(FriendNote(id: id, kind: .recommend, outcome: "added"), firstName: "Sam"), "Sam has it in their library")
        XCTAssertEqual(FriendNoteCopy.sentStatus(FriendNote(id: id, kind: .spot, percent: 60), firstName: "Sam"), "Waiting for Sam at 60%")
        XCTAssertEqual(FriendNoteCopy.sentStatus(FriendNote(id: id, kind: .spot, percent: 60, reachedAt: "2026-12-15T10:00:00+00:00"), firstName: "Sam"), "Sam reached it")
    }

    func testTheFriendsRowLeadsWithWhatIsWaiting() {
        var n = BookFriendNotes()
        XCTAssertEqual(FriendNoteCopy.rowValue(n), "Recommend or read together")
        n.sent = [FriendNote(id: UUID(), kind: .recommend), FriendNote(id: UUID(), kind: .recommend)]
        XCTAssertEqual(FriendNoteCopy.rowValue(n), "2 sent")
        n.received = [FriendNote(id: UUID(), kind: .recommend)]
        XCTAssertEqual(FriendNoteCopy.rowValue(n), "1 from a friend")
        n.waiting = [WaitingNote(id: UUID(), percent: 70, book: book, author: person(sam, "Sam Rivers")), WaitingNote(id: UUID(), percent: 80, book: book, author: person(jo, "Jo Park"))]
        XCTAssertEqual(FriendNoteCopy.rowValue(n), "2 notes waiting")
    }

    func testTheFriendsTabShowsOpenRecommendationsAndRecentlyReachedNotes() {
        let now = ISO8601.parse("2026-12-15T12:00:00+00:00")!
        let mine = person(me, "Connor A")
        let notes = [
            FriendNote(id: UUID(), kind: .recommend, recipient: mine),
            FriendNote(id: UUID(), kind: .recommend, outcome: "added", recipient: mine),
            FriendNote(id: UUID(), kind: .recommend, recipient: person(sam, "Sam Rivers")),
            FriendNote(id: UUID(), kind: .spot, percent: 10, reachedAt: "2026-12-14T12:00:00+00:00", recipient: mine),
            FriendNote(id: UUID(), kind: .spot, percent: 20, reachedAt: "2026-11-01T12:00:00+00:00", recipient: mine),
            FriendNote(id: UUID(), kind: .spot, percent: 30, recipient: mine),
        ]
        let split = FriendNoteCopy.inbox(notes: notes, me: me, now: now)
        XCTAssertEqual(split.recommendations.count, 1)
        XCTAssertEqual(split.reached.map(\.percent), [10])
    }

    func testErrorsInWords() {
        XCTAssertEqual(FriendNoteCopy.error("friend_note_rate_limit"), "You've sent a lot today. Try again tomorrow.")
        XCTAssertEqual(FriendNoteCopy.error("violates friend_notes_one_recommendation"), "You've already recommended this book to them.")
        XCTAssertEqual(FriendNoteCopy.error("new row violates row-level security policy"), "You can only send this to a friend.")
        XCTAssertEqual(FriendNoteCopy.error("buddy_read_full"), "A buddy read holds 20 readers. For a bigger group, start a club.")
        XCTAssertEqual(FriendNoteCopy.error("???"), "That didn't go through. Try again.")
    }

    func testNotificationsReadLikeTheWebsite() throws {
        func note(_ kind: String, _ data: String, about: String? = nil) throws -> AppNotification {
            try JSONDecoder().decode(AppNotification.self, from: Data(#"{"id":"00000000-0000-4000-8000-0000000000d1","kind":"\#(kind)","club_id":null,"subject_id":\#(about.map { "\"\($0)\"" } ?? "null"),"data":\#(data),"created_at":"2026-12-15T10:00:00+00:00","updated_at":"2026-12-15T10:00:00+00:00","read_at":null}"#.utf8))
        }
        let bookId = "00000000-0000-4000-8000-00000000000b"
        let waiting = try note("spot_note", #"{"actor_name":"Sam","book_title":"Piranesi","book_id":"\#(bookId)","percent":45}"#)
        XCTAssertEqual(waiting.text().title, "Sam left you a note in Piranesi")
        XCTAssertEqual(waiting.text().body, "It opens when you reach 45%.")
        XCTAssertEqual(waiting.destination, .book(UUID(uuidString: bookId)!))
        let rec = try note("recommendation", #"{"actor_name":"Sam","book_title":"Piranesi","book_id":"\#(bookId)","snippet":"So you."}"#)
        XCTAssertEqual(rec.text().title, "Sam thinks you'd like Piranesi")
        XCTAssertEqual(rec.text().body, "So you.")
        XCTAssertEqual(rec.destination, .friends)
        let invite = try note("buddy_invite", #"{"actor_name":"Sam","book_title":"Piranesi"}"#)
        XCTAssertEqual(invite.text().title, "Sam invited you to buddy read Piranesi")
        XCTAssertEqual(invite.destination, .friends)
        XCTAssertEqual(AppNotification.destination(forPath: "/buddy-reads/abc"), .friends)
        // With the buddy read's id, its own page (the website's /buddy-reads/<id>).
        let read = UUID(uuidString: "00000000-0000-4000-8000-0000000000e1")!
        XCTAssertEqual(try note("buddy_week", #"{"book_title":"Piranesi"}"#, about: read.uuidString).destination, .buddyRead(read))
        XCTAssertEqual(AppNotification.destination(forPath: "/buddy-reads/\(read.uuidString.lowercased())"), .buddyRead(read))
    }

    /// Back from a club screen a push or link opened goes to that club, not the list of clubs.
    func testClubLinksKeepTheClubBehindThem() {
        let club = UUID(), item = UUID()
        XCTAssertEqual(ClubRoute.meeting(clubId: club, meetingId: item).withClubBehind, [.club(club), .meeting(clubId: club, meetingId: item)])
        XCTAssertEqual(ClubRoute.discussion(clubId: club, clubBookId: item).withClubBehind, [.club(club), .discussion(clubId: club, clubBookId: item)])
        XCTAssertEqual(ClubRoute.club(club).withClubBehind, [.club(club)])
        XCTAssertEqual(ClubRoute.goals.withClubBehind, [.goals])
    }
}
