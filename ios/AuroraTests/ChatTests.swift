import XCTest
@testable import Aurora

/// Messages in words and rows: the same cases as src/domain/chat.test.ts, and what the database
/// hands out, decoded.
final class ChatTests: XCTestCase {
    private let ana = Person(id: UUID(), username: "ana", displayName: "Ana", avatarUrl: nil)
    private let ben = Person(id: UUID(), username: "ben", displayName: "Ben", avatarUrl: nil)
    private let piranesi = BookSummary(id: UUID(), title: "Piranesi", authors: ["Susanna Clarke"], coverUrl: nil)
    private let utc = TimeZone(identifier: "UTC")!
    private let newYork = TimeZone(identifier: "America/New_York")!
    private let now = Timestamp.date("2026-12-24T20:00:00+00:00")!
    private let noon = "2026-12-24T12:00:00+00:00"

    /// Ids in the order of their numbers, as the database breaks a tie.
    private func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }

    private func message(_ n: Int, _ at: String, by author: Person? = nil, body: String? = "", state: ChatMessage.State = .open,
                         event: ChatEvent? = nil, book: BookSummary? = nil, percent: Double? = nil) -> ChatMessage {
        ChatMessage(id: id(n), kind: event == nil ? "text" : "event", state: state, createdAt: at, author: author ?? ana,
                    body: state == .open && event == nil ? (body == "" ? "words \(n)" : body) : nil, event: event, book: book, percent: percent)
    }

    private func friends(last: ChatMessage? = nil, friend: Person?? = nil) -> Conversation {
        Conversation(id: UUID(), kind: "friends", at: noon, last: last, friend: friend ?? ana)
    }

    private func club(last: ChatMessage? = nil, members: Int = 4, book: BookSummary? = nil, muted: Bool = false) -> Conversation {
        Conversation(id: UUID(), kind: "club", at: noon, muted: muted, last: last,
                     club: .init(id: UUID(), name: "Night Owls", role: .member, members: members, book: book))
    }

    // MARK: Covered messages

    func testCoveredMessagesSayWhichBookAndWhenTheyOpen() {
        XCTAssertEqual(Chat.coverLine("Piranesi", percent: 41.2), "About Piranesi. Opens when you reach 42%.")
        XCTAssertEqual(Chat.coverLine("Piranesi", percent: 100), "About Piranesi. Opens when you finish it.")
        XCTAssertEqual(Chat.coverLine("Piranesi", percent: 0), "About Piranesi. Opens when you start it.")
        XCTAssertEqual(Chat.coverHint(41.2), "Covered for anyone who hasn't reached 42%")
        XCTAssertEqual(Chat.coverHint(100), "Covered for anyone who hasn't finished")
        XCTAssertEqual(Chat.coverHint(0), "Covered for anyone who doesn't have it")
    }

    // MARK: The Messages list

    func testAConversationIsNamedAfterTheClubOrTheFriend() {
        XCTAssertEqual(club().name, "Night Owls")
        XCTAssertEqual(friends().name, "Ana")
        XCTAssertEqual(friends(friend: .some(nil)).name, "Former member")
    }

    func testPreviews() {
        func preview(_ c: Conversation, filter: Bool = true) -> String { Chat.preview(c, me: ben.id, filter: filter, zone: utc) }
        XCTAssertEqual(preview(friends(last: message(1, noon))), "words 1")
        XCTAssertEqual(preview(friends(last: message(1, noon, by: ben))), "You: words 1")
        XCTAssertEqual(preview(club(last: message(1, noon))), "Ana: words 1")
        XCTAssertEqual(preview(friends(last: message(1, noon, body: "oh shit"))), "oh s•••")
        XCTAssertEqual(preview(friends(last: message(1, noon, body: "oh shit")), filter: false), "oh shit")
        XCTAssertEqual(preview(friends(last: message(1, noon, body: "a\n\nb"))), "a b")
    }

    func testPreviewsNeverGiveAwayWhatCantBeRead() {
        func preview(_ c: Conversation) -> String { Chat.preview(c, me: ben.id, filter: true, zone: utc) }
        let covered = message(1, noon, state: .covered, book: piranesi, percent: 40)
        XCTAssertEqual(preview(friends(last: covered)), "Wrote about Piranesi")
        XCTAssertEqual(preview(club(last: covered)), "Ana wrote about Piranesi")
        XCTAssertEqual(preview(club(last: message(1, noon, state: .deleted))), "Message deleted")
        XCTAssertEqual(preview(club(last: message(1, noon, state: .hidden))), "Hidden by a club admin")
        XCTAssertEqual(preview(club(last: message(1, noon, event: ChatEvent(type: "joined")))), "Ana joined")
        XCTAssertEqual(preview(club()), "No messages yet")
    }

    func testTheLineUnderAChatsName() {
        XCTAssertEqual(Chat.subtitle(club()), "4 members")
        XCTAssertEqual(Chat.subtitle(club(members: 1, book: piranesi, muted: true)), "1 member · Reading Piranesi · Muted")
        XCTAssertEqual(Chat.subtitle(club(members: 3, book: piranesi), short: true), "Reading Piranesi")
        XCTAssertEqual(Chat.subtitle(club(), short: true), "4 members")
        XCTAssertNil(Chat.subtitle(friends()))
    }

    // MARK: Club news

    func testClubNewsReadsAsOneLine() {
        func line(_ event: ChatEvent) -> String { Chat.eventLine(event, name: "Ana", zone: newYork) }
        XCTAssertEqual(line(ChatEvent(type: "meeting", title: "Part two", meetingId: UUID(), startsAt: "2026-12-30T00:00:00Z")),
                       "Ana scheduled Part two, Tue, Dec 29, 7:00 PM")
        XCTAssertEqual(line(ChatEvent(type: "meeting", title: "Part two", canceled: true)), "Ana scheduled Part two, now canceled")
        XCTAssertEqual(line(ChatEvent(type: "nominating", title: "January pick")), "Nominations are open for January pick")
        XCTAssertEqual(line(ChatEvent(type: "voting", title: "January pick")), "Voting is open for January pick")
        XCTAssertEqual(line(ChatEvent(type: "poll", title: "Snacks?")), "Ana started a poll: Snacks?")
        XCTAssertEqual(line(ChatEvent(type: "book", title: "Piranesi", status: "current")), "The club is now reading Piranesi")
        XCTAssertEqual(line(ChatEvent(type: "book", title: "Piranesi", status: "upcoming")), "Ana added Piranesi to the reading list")
        XCTAssertEqual(line(ChatEvent(type: "book", title: "Piranesi", status: "finished")), "Ana added Piranesi to past books")
        XCTAssertEqual(line(ChatEvent(type: "joined")), "Ana joined")
        XCTAssertEqual(line(ChatEvent(type: "something newer")), "News from the club")
    }

    func testClubNewsLeadsToWhatItsAbout() {
        let club = UUID(), meeting = UUID(), book = UUID()
        func place(_ event: ChatEvent, by author: Person?) -> AppNotification.Destination? {
            Chat.eventDestination(event, clubId: club, author: author)
        }
        XCTAssertEqual(place(ChatEvent(type: "meeting", meetingId: meeting), by: ana), .club(.meeting(clubId: club, meetingId: meeting)))
        // A canceled meeting has no page: the club's meetings.
        XCTAssertEqual(place(ChatEvent(type: "meeting", canceled: true), by: ana), .club(.meetings(club)))
        XCTAssertEqual(place(ChatEvent(type: "voting"), by: ana), .club(.vote(club)))
        XCTAssertEqual(place(ChatEvent(type: "poll"), by: ana), .club(.polls(club)))
        XCTAssertEqual(place(ChatEvent(type: "book", bookId: book), by: ana), .book(book))
        XCTAssertEqual(place(ChatEvent(type: "joined"), by: ana), .person("ana"))
        XCTAssertNil(place(ChatEvent(type: "joined"), by: nil))
    }

    // MARK: Links

    func testLinksLeaveOutThePunctuationAfterThem() {
        let link = "https://zoom.us/j/1?a=b"
        XCTAssertEqual(Chat.parts("Zoom: \(link). See you!"),
                       [.init(text: "Zoom: "), .init(text: link, url: URL(string: link)), .init(text: ". See you!")])
        XCTAssertEqual(Chat.parts("no links"), [.init(text: "no links")])
    }

    func testOnlyWebAddressesBecomeLinks() {
        let text = "javascript:alert(1) file:///etc"
        XCTAssertEqual(Chat.parts(text), [.init(text: text)])
    }

    func testALinkToABookIsABook() {
        let book = UUID(), link = "https://bookworms.live/books/\(book.uuidString.lowercased())"
        XCTAssertEqual(Chat.sharedBook(link), .init(id: book, words: ""))
        XCTAssertEqual(Chat.sharedBook(AppConfig.bookURL(book).absoluteString), .init(id: book, words: ""))
        XCTAssertEqual(Chat.sharedBook("This one next?\n\(link)"), .init(id: book, words: "This one next?"))
        XCTAssertEqual(Chat.sharedBook("\(link) for January"), .init(id: book, words: "for January"))
        // In the middle of a sentence the link stays.
        XCTAssertEqual(Chat.sharedBook("Is \(link) the one?"), .init(id: book, words: "Is \(link) the one?"))
        for other in ["https://example.com/books/\(book)", "https://bookworms.live/books/new", "\(link)/share", "https://bookworms.live/clubs/\(book)", "no links"] {
            XCTAssertNil(Chat.sharedBook(other), other)
        }
    }

    // MARK: Rows

    func testATimeNamesTheDayOnce() {
        func label(_ at: String, sameDay: Bool, _ zone: TimeZone) -> String {
            Chat.stretchLabel(Timestamp.date(at)!, sameDay: sameDay, zone: zone, now: now)
        }
        XCTAssertEqual(label("2026-12-24T14:34:00Z", sameDay: false, newYork), "Today 9:34 AM")
        XCTAssertEqual(label("2026-12-24T17:45:00Z", sameDay: true, newYork), "12:45 PM")
        XCTAssertEqual(label("2026-12-17T12:00:00Z", sameDay: false, utc), "Thu, Dec 17, 12:00 PM")
    }

    func testAnHourOfQuietStartsANewStretch() {
        func headings(_ second: String) -> [String] {
            Chat.rows([message(1, "2026-12-24T10:00:00+00:00"), message(2, second)], zone: utc, now: now).compactMap { row -> String? in
                if case .time(_, let label) = row { return label }
                return nil
            }
        }
        XCTAssertEqual(headings("2026-12-24T10:59:59+00:00"), ["Today 10:00 AM"])
        XCTAssertEqual(headings("2026-12-24T11:00:00+00:00"), ["Today 10:00 AM", "11:00 AM"])
    }

    func testOnlyEditedAndHiddenAreSaidUnderAMessage() {
        var said = message(1, noon)
        XCTAssertNil(Chat.foot(said))
        said.editedAt = noon
        said.hidden = true
        XCTAssertEqual(Chat.foot(said), "Edited · Hidden from the club")
    }

    func testDaysAreNamedInTheReadersOwnZone() {
        func label(_ at: String, _ zone: TimeZone) -> String { Chat.dayLabel(Timestamp.date(at)!, zone: zone, now: now) }
        XCTAssertEqual(label("2026-12-24T03:00:00Z", utc), "Today")
        // Still the 23rd in New York.
        XCTAssertEqual(label("2026-12-24T03:00:00Z", newYork), "Yesterday")
        XCTAssertEqual(label("2026-12-20T12:00:00Z", utc), "Sunday")
        XCTAssertEqual(label("2026-12-17T12:00:00Z", utc), "Thu, Dec 17")
        XCTAssertEqual(label("2025-12-17T12:00:00Z", utc), "Dec 17, 2025")
    }

    func testAStretchOfTalkHasItsTimeAndOnePersonsRunIsJoined() {
        let rows = Chat.rows([
            message(1, "2026-12-23T10:00:00+00:00"),
            message(2, "2026-12-24T10:00:00+00:00"),
            message(3, "2026-12-24T10:01:00+00:00"),
            message(4, "2026-12-24T10:02:00+00:00", by: ben),
            message(5, "2026-12-24T11:30:00+00:00", by: ben),
        ], zone: utc, now: now)
        XCTAssertEqual(rows.map(short), ["Yesterday 10:00 AM", "words 1+", "Today 10:00 AM", "words 2+", "words 3", "words 4+", "11:30 AM", "words 5+"])
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
    }

    func testALineOfClubNewsBreaksARun() {
        let rows = Chat.rows([
            message(1, "2026-12-24T10:00:00+00:00"),
            message(2, "2026-12-24T10:00:30+00:00", event: ChatEvent(type: "joined")),
            message(3, "2026-12-24T10:01:00+00:00"),
        ], zone: utc, now: now)
        XCTAssertEqual(rows.map(short), ["Today 10:00 AM", "words 1+", "news+", "words 3+"])
    }

    private func short(_ row: Chat.Row) -> String {
        switch row {
        case .time(_, let label): label
        case .message(let m, let first): (m.body ?? "news") + (first ? "+" : "")
        }
    }

    // MARK: Keeping an open chat current

    private func at(_ n: Int) -> String { "2026-12-24T10:00:0\(n)+00:00" }
    private func page(_ messages: [ChatMessage], next: MessagePage.Start? = nil) -> MessagePage {
        MessagePage(messages: messages.reversed(), next: next)
    }

    func testTheNewestPageIsTheTruthAndEarlierMessagesStay() {
        var chat = Chat.Loaded(page([message(1, at(1)), message(2, at(2)), message(3, at(3))]))
        // 2 was edited, 3 is gone (its writer was blocked) and 4 is new.
        chat.merge(latest: page([message(2, at(2), body: "edited"), message(4, at(4))], next: .init(before: at(2), beforeId: id(2))))
        XCTAssertEqual(chat.messages.map(\.body), ["words 1", "edited", "words 4"])
        XCTAssertNil(chat.next)
    }

    func testStartsOverWhenMoreCameInThanAPageHolds() {
        var chat = Chat.Loaded(page([message(1, at(1))]))
        let next = MessagePage.Start(before: at(5), beforeId: id(5))
        chat.merge(latest: page([message(5, at(5)), message(6, at(6))], next: next))
        XCTAssertEqual(chat.messages.map(\.id), [id(5), id(6)])
        XCTAssertEqual(chat.next, next)
    }

    func testEmptiesAChatWhoseLastMessageIsGone() {
        var chat = Chat.Loaded(page([message(1, at(1))]))
        chat.merge(latest: page([]))
        XCTAssertEqual(chat.messages, [])
    }

    func testAnOlderPageGoesInFrontOnce() {
        var chat = Chat.Loaded(page([message(3, at(3))], next: .init(before: at(3), beforeId: id(3))))
        chat.merge(older: page([message(1, at(1)), message(2, at(2)), message(3, at(3))]))
        XCTAssertEqual(chat.messages.map(\.id), [id(1), id(2), id(3)])
        XCTAssertNil(chat.next)
    }

    /// The copy that says "Sending…" becomes the real message in place, not a second row.
    func testAMessageYouSentKeepsItsRow() {
        let client = UUID()
        var sent = message(1, at(1))
        sent.clientId = client
        guard case .message(let m, let first) = Chat.rows([sent], zone: utc, now: now)[1] else { return XCTFail("no message") }
        XCTAssertEqual(Chat.Row.message(m, first: first).id, client.uuidString)
    }

    // MARK: Reactions

    func testYourReactionCountsAtOnce() {
        let two = [ChatMessage.Reaction(kind: "love", count: 1, mine: false)]
        XCTAssertEqual(Chat.toggled(two, kind: "love", on: true), [.init(kind: "love", count: 2, mine: true)])
        XCTAssertEqual(Chat.toggled(two, kind: "love", on: false), two)
        XCTAssertEqual(Chat.toggled([.init(kind: "love", count: 1, mine: true)], kind: "love", on: false), [])
        XCTAssertEqual(Chat.toggled([], kind: "love", on: true), [.init(kind: "love", count: 1, mine: true)])
    }

    // MARK: Why you can't write

    func testWhyYouCantWrite() {
        XCTAssertNil(Chat.writingNote(.yes, name: "Ana"))
        XCTAssertEqual(Chat.writingNote(.notFriends, name: "Ana"), "You and Ana aren't friends on Book Worms, so you can't message each other.")
        XCTAssertEqual(Chat.writingNote(.offMe, name: "Ana"), "You turned messages off in Settings.")
        XCTAssertEqual(Chat.writingNote(.offThem, name: "Ana"), "Ana isn't taking messages right now.")
        XCTAssertEqual(Chat.writingNote(.no, name: "Ana"), "You can't write here anymore.")
        XCTAssertEqual(Chat.sendProblem(CancellationError(), code: "54000"), "That's a lot of messages at once. Wait a moment, then try again.")
        XCTAssertEqual(Chat.sendProblem(CancellationError(), code: "42501"), "You can't write here right now.")
        XCTAssertEqual(Chat.sendProblem(CancellationError(), code: "P0002"), "The message you replied to is gone.")
        XCTAssertEqual(Chat.sendProblem(CancellationError(), code: nil), "Not sent. Try again.")
        XCTAssertEqual(Chat.sendProblem(URLError(.notConnectedToInternet), code: nil), "Not sent. You're offline. Check your connection and try again.")
    }

    // MARK: What the database hands out

    func testDecodesAPageOfMessages() throws {
        let json = #"""
        {"messages": [
          {"id": "00000000-0000-4000-8000-000000000002", "kind": "text", "state": "covered", "created_at": "2026-12-24T10:00:02.123456+00:00",
           "edited_at": null, "author": {"id": "00000000-0000-4000-8000-000000000009", "username": "ana", "display_name": "Ana", "avatar_url": null},
           "body": null, "client_id": null, "event": null, "hidden": false,
           "book": {"id": "00000000-0000-4000-8000-000000000005", "title": "Piranesi", "authors": ["Susanna Clarke"], "cover_url": null},
           "percent": 41.2, "covered_by_other": false, "can_reveal": true, "reply": null, "reactions": []},
          {"id": "00000000-0000-4000-8000-000000000001", "kind": "event", "state": "open", "created_at": "2026-12-24T10:00:01+00:00",
           "edited_at": null, "author": null, "body": null, "client_id": null,
           "event": {"type": "meeting", "meeting_id": "00000000-0000-4000-8000-000000000007", "title": "Part two", "starts_at": "2026-12-30T00:00:00+00:00"},
           "hidden": false, "book": null, "percent": null, "covered_by_other": false, "can_reveal": false, "reply": null,
           "reactions": [{"kind": "love", "count": 2, "mine": true}]}
        ], "next": {"before": "2026-12-24T10:00:01+00:00", "before_id": "00000000-0000-4000-8000-000000000001"}}
        """#
        let page = try JSONDecoder().decode(MessagePage.self, from: Data(json.utf8))
        XCTAssertEqual(page.messages.map(\.state), [.covered, .open])
        XCTAssertTrue(page.messages[0].canReveal)
        XCTAssertEqual(page.messages[1].authorName, "Former member")
        XCTAssertEqual(page.messages[1].event?.title, "Part two")
        XCTAssertEqual(page.next?.beforeId, id(1))
    }

    func testAStateFromANewerVersionShowsAsHidden() throws {
        XCTAssertEqual(try JSONDecoder().decode([ChatMessage.State].self, from: Data(#"["open", "frozen"]"#.utf8)), [.open, .hidden])
        XCTAssertEqual(try JSONDecoder().decode([Conversation.Writing].self, from: Data(#"["off_them", "paused"]"#.utf8)), [.offThem, .no])
    }

    // MARK: Pushes

    private func notification(_ kind: String, subject: UUID?, snippet: String? = "See you Thursday") -> AppNotification {
        AppNotification(id: UUID(), kind: kind, clubId: nil, subjectId: subject,
                        data: .init(actorName: "Ana", clubName: "Night Owls", snippet: snippet), createdAt: noon, updatedAt: noon, readAt: nil)
    }

    func testPushesReadLikeTheWebsiteAndOpenTheChat() {
        let chat = UUID()
        XCTAssertEqual(notification("message", subject: chat).text(), .init(title: "Ana", body: "See you Thursday"))
        XCTAssertEqual(notification("club_message", subject: chat).text().title, "Ana in Night Owls")
        XCTAssertEqual(notification("message_reply", subject: chat).text().title, "Ana replied to you in Night Owls")
        // Tied to a book: never its words.
        XCTAssertEqual(notification("message", subject: chat, snippet: nil).text().body, "Sent a message about a book")
        XCTAssertEqual(notification("message", subject: chat).destination, .chat(chat))
        XCTAssertEqual(notification("message", subject: nil).destination, .messages)
    }

    func testMessagesCanPushButNeverEmail() {
        XCTAssertEqual(NotifyPrefs.defaults["messages"], .init(push: true, email: false))
        XCTAssertEqual(NotifyPrefs.categories.map(\.key).filter { !NotifyPrefs.canEmail($0) }, ["messages"])
        XCTAssertEqual(NotifyPrefs.categories.first?.key, "messages")
    }

    // MARK: Live updates

    func testTheSignalSaysOnlyWhichConversation() {
        let chat = UUID()
        XCTAssertEqual(ChatInbox.conversation(in: ["payload": ["conversation": .string(chat.uuidString.lowercased())]]), chat)
        XCTAssertEqual(ChatInbox.conversation(in: ["conversation": .string(chat.uuidString)]), chat)
        XCTAssertNil(ChatInbox.conversation(in: ["payload": [:]]))
    }

    /// A chat comes back when the app reopens where you left it.
    func testAChatIsKeptWithYourPlace() throws {
        for route in [ChatRoute.conversation(UUID()), .friend("ana")] {
            XCTAssertEqual(try JSONDecoder().decode(ChatRoute.self, from: JSONEncoder().encode(route)), route)
        }
    }
}
