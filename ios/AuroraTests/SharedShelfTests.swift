import XCTest
@testable import Aurora

/// Shelves worth sharing: reading what the database hands back, the words around a shelf, and
/// where its notifications and links lead. Mirrors src/domain/shelves.test.ts.
final class SharedShelfTests: XCTestCase {
    private let priya = "00000000-0000-4000-8000-0000000000a1"
    private let sam = "00000000-0000-4000-8000-0000000000a2"
    private let shelfId = "0b9d6f0e-3c1a-4d2b-9e7f-1a2b3c4d5e6f"

    private func person(_ id: String, _ name: String) -> String {
        #"{"id":"\#(id)","username":"\#(name.lowercased().prefix(5))","display_name":"\#(name)","avatar_url":null}"#
    }

    private func book(_ n: Int) -> String {
        #"{"id":"00000000-0000-4000-8000-00000000000\#(n)","title":"Book \#(n)","authors":["Somebody"],"cover_url":null}"#
    }

    private func row(viewer: String = "friend", owner: Bool = true, more: String = "") -> String {
        let books = [
            #"{"book":\#(book(1)),"note":"The one everyone means.","mine":{"status":"finished","percent":100}}"#,
            #"{"book":\#(book(2)),"suggested_by":\#(person(sam, "Sam Rivera"))}"#,
            #"{"book":null}"#,
        ].joined(separator: ",")
        let last = #"{"author_id":"\#(sam)","author_name":"Sam","body":"No Goblin Emperor?","created_at":"2026-12-27T16:00:00Z"}"#
        return #"{"id":"\#(shelfId)","name":"Cozy fantasy for beginners","description":"Start here.","numbered":true,"visibility":"link","shared_at":"2026-12-27T15:00:00Z","owner":\#(owner ? person(priya, "Priya Shah") : "null"),"count":12,"my_read":7,"missing":4,"books":[\#(books)],"viewer":"\#(viewer)","cheers":[{"emoji":"clap","from_user":"\#(sam)"}],"reply_count":2,"last_reply":\#(last),"can_answer":true\#(more)}"#
    }

    // MARK: Shelves from the database

    func testReadsAShelfAndLeavesOutARowWithNoBook() throws {
        let shelf = try XCTUnwrap(SharedShelf.decode(Data(row().utf8)))
        XCTAssertEqual(shelf.name, "Cozy fantasy for beginners")
        XCTAssertEqual(shelf.books.map(\.book.title), ["Book 1", "Book 2"])
        XCTAssertNil(shelf.books[0].entryId)
        XCTAssertEqual(shelf.books[0].note, "The one everyone means.")
        XCTAssertNil(shelf.books[0].suggestedBy)
        XCTAssertEqual(shelf.books[0].mine, SharedShelf.Book.Mine(status: "finished", percent: 100))
        XCTAssertNil(shelf.books[1].note)
        XCTAssertNil(shelf.books[1].mine)
        XCTAssertEqual(shelf.books[1].suggestedBy?.displayName, "Sam Rivera")
        XCTAssertTrue(shelf.numbered)
        XCTAssertEqual(shelf.visibility, .link)
        XCTAssertEqual(shelf.count, 12)
        XCTAssertEqual(shelf.myRead, 7)
        XCTAssertEqual(shelf.missing, 4)
        XCTAssertTrue(shelf.canAnswer)
        XCTAssertEqual(shelf.replyCount, 2)
        XCTAssertEqual(shelf.lastReply?.body, "No Goblin Emperor?")
        XCTAssertTrue(shelf.replies.isEmpty)
        XCTAssertTrue(shelf.suggestions.isEmpty)
        XCTAssertNil(shelf.copies)
        XCTAssertNil(shelf.copiedFrom)
    }

    func testFillsInWhatSomebodyWithOnlyTheLinkIsNotTold() throws {
        let json = #"{"id":"\#(shelfId)","name":"Cozy","owner":\#(person(priya, "Priya Shah")),"viewer":"link","books":[{"book":\#(book(1))}]}"#
        let shelf = try XCTUnwrap(SharedShelf.decode(Data(json.utf8)))
        XCTAssertNil(shelf.sharedAt)
        XCTAssertNil(shelf.myRead)
        XCTAssertNil(shelf.missing)
        XCTAssertEqual(shelf.count, 1)
        XCTAssertTrue(shelf.cheers.isEmpty)
        XCTAssertEqual(shelf.replyCount, 0)
        XCTAssertNil(shelf.lastReply)
        XCTAssertFalse(shelf.canAnswer)
        XCTAssertEqual(shelf.visibility, .library)
        XCTAssertFalse(shelf.numbered)
        XCTAssertEqual(shelf.viewer, .link)
    }

    func testIsNothingForAnythingThatIsNotAShelf() {
        XCTAssertNil(SharedShelf.decode(Data("null".utf8)))
        XCTAssertNil(SharedShelf.decode(Data(row(owner: false).utf8)))
        XCTAssertNil(SharedShelf.decode(Data(row(viewer: "somebody").utf8)))
        let list = "[\(row()),null,{\"id\":\"x\"}]"
        XCTAssertEqual(SharedShelf.decodeList(Data(list.utf8)).map(\.id.uuidString), [shelfId.uppercased()])
        XCTAssertTrue(SharedShelf.decodeList(Data("null".utf8)).isEmpty)
    }

    func testReadsThePageWithItsThreadAndSuggestions() throws {
        let reply = #"{"id":"00000000-0000-4000-8000-0000000000d1","author":\#(person(sam, "Sam Rivera")),"body":"No Goblin Emperor?","created_at":"2026-12-27T16:00:00Z"}"#
        let lost = #"{"id":"00000000-0000-4000-8000-0000000000d2","author":null,"body":"?","created_at":"2026-12-27T17:00:00Z"}"#
        let suggestion = #"{"id":"00000000-0000-4000-8000-0000000000e1","from":\#(person(sam, "Sam Rivera")),"book":\#(book(3)),"note":"All kindness and court gossip.","created_at":"2026-12-27T18:00:00Z"}"#
        let more = #","replies":[\#(reply),\#(lost)],"suggestions":[\#(suggestion),{"id":"x"}],"copies":{"count":1,"latest_name":"Maya Lopez"}"#
        let shelf = try XCTUnwrap(SharedShelf.decode(Data(row(viewer: "owner", more: more).utf8)))
        XCTAssertEqual(shelf.viewer, .owner)
        XCTAssertEqual(shelf.replies.map(\.body), ["No Goblin Emperor?"])
        XCTAssertEqual(shelf.suggestions.map(\.book.title), ["Book 3"])
        XCTAssertEqual(shelf.suggestions.first?.note, "All kindness and court gossip.")
        XCTAssertEqual(shelf.copies, SharedShelf.Copies(count: 1, latestName: "Maya Lopez"))
    }

    func testKeepsWhereACopyCameFromEvenOnceThatShelfIsClosed() throws {
        let more = #","copied_from":{"owner":\#(person(priya, "Priya Shah")),"shelf":null}"#
        let from = try XCTUnwrap(SharedShelf.decode(Data(row(viewer: "owner", more: more).utf8))?.copiedFrom)
        XCTAssertEqual(from.owner?.displayName, "Priya Shah")
        XCTAssertNil(from.shelf)
        XCTAssertEqual(ShelfWords.copiedFromText(from), "Saved from Priya's shelf")
        XCTAssertEqual(ShelfWords.copiedFromText(SharedShelf.CopiedFrom(owner: nil, shelf: nil)), "Saved from a friend's shelf")
    }

    func testACheerShowsBeforeTheServerAnswers() throws {
        let shelf = try XCTUnwrap(SharedShelf.decode(Data(row().utf8)))
        let me = UUID()
        let given = shelf.cheered(.fire, by: me, given: true)
        XCTAssertEqual(given.cheers.count, 2)
        // Twice is still one.
        XCTAssertEqual(given.cheered(.fire, by: me, given: true).cheers.count, 2)
        XCTAssertEqual(given.cheered(.fire, by: me, given: false).cheers.count, 1)
    }

    // MARK: A shelf's address

    func testTheAddressIsTheSameEverywhereAndReadBackFromAPath() throws {
        let id = try XCTUnwrap(UUID(uuidString: shelfId))
        XCTAssertEqual(ShelfWords.path(id), "/shelves/\(shelfId)")
        XCTAssertEqual(ShelfWords.url(id).absoluteString, AppConfig.webURL.appending(path: "shelves/\(shelfId)").absoluteString)
        XCTAssertEqual(ShelfWords.id(fromPath: "/shelves/\(shelfId)"), id)
        XCTAssertEqual(ShelfWords.id(fromPath: "/shelves/\(shelfId.uppercased())/"), id)
        XCTAssertNil(ShelfWords.id(fromPath: "/shelves/not-an-id"))
        XCTAssertNil(ShelfWords.id(fromPath: "/shelf/\(shelfId)"))
        XCTAssertNil(ShelfWords.id(fromPath: "/shelves/\(shelfId)/more"))
    }

    func testALinkToAShelfOpensItInTheApp() throws {
        let id = try XCTUnwrap(UUID(uuidString: shelfId))
        let link = try XCTUnwrap(URL(string: "https://bookworms.live/shelves/\(shelfId.uppercased())"))
        XCTAssertEqual(DeepLinks.webRoute(for: link), .notification("/shelves/\(shelfId)"))
        let replies = try XCTUnwrap(URL(string: "https://bookworms.live/shelves/\(shelfId)#replies"))
        XCTAssertEqual(DeepLinks.webRoute(for: replies), .notification("/shelves/\(shelfId)#replies"))
        XCTAssertNil(DeepLinks.webRoute(for: try XCTUnwrap(URL(string: "https://bookworms.live/shelves/not-an-id"))))
        XCTAssertNil(DeepLinks.webRoute(for: try XCTUnwrap(URL(string: "https://bookworms.live/shelves/\(shelfId)/more"))))

        XCTAssertEqual(AppNotification.destination(forPath: "/shelves/\(shelfId)"), .shelf(id, replies: false))
        XCTAssertEqual(AppNotification.destination(forPath: "/shelves/\(shelfId)#replies"), .shelf(id, replies: true))
        XCTAssertEqual(AppNotification.destination(forPath: "/shelves/\(shelfId)#suggestions"), .shelf(id, replies: false))
        XCTAssertEqual(AppNotification.destination(forPath: "/shelves"), .cheers)
    }

    func testTheRouteKeepsWhereItOpens() throws {
        let id = try XCTUnwrap(UUID(uuidString: shelfId))
        let route = ShelfRoute(id: id, replies: true)
        let back = try JSONDecoder().decode(ShelfRoute.self, from: JSONEncoder().encode(route))
        XCTAssertEqual(back, route)
        XCTAssertFalse(ShelfRoute(id: id).replies)
    }

    // MARK: What a shelf says

    func testCountsItsBooksAndSaysWhenTheyAreNumbered() {
        XCTAssertEqual(ShelfWords.facts(count: 12, numbered: true), "12 books · numbered")
        XCTAssertEqual(ShelfWords.facts(count: 1, numbered: false), "1 book")
    }

    func testSaysHowManyYouHaveRead() {
        XCTAssertEqual(ShelfWords.progressText(count: 12, myRead: 7), "You've read 7 of 12")
        XCTAssertEqual(ShelfWords.progressText(count: 12, myRead: 12), "You've read all 12")
        XCTAssertEqual(ShelfWords.progressText(count: 1, myRead: 1), "You've read it")
        XCTAssertEqual(ShelfWords.progressText(count: 12, myRead: 0), "You've read 0 of 12")
        XCTAssertNil(ShelfWords.progressText(count: 12, myRead: nil))
        XCTAssertNil(ShelfWords.progressText(count: 0, myRead: 0))
        XCTAssertEqual(ShelfWords.feedFacts(count: 12, myRead: 7), "12 books · you've read 7")
        XCTAssertEqual(ShelfWords.feedFacts(count: 12, myRead: 12), "12 books · you've read them all")
        XCTAssertEqual(ShelfWords.feedFacts(count: 12, myRead: 0), "12 books")
    }

    func testCountsTheCoversThatDoNotFit() {
        XCTAssertEqual(ShelfWords.moreCovers(count: 12, shown: 5), "+7")
        XCTAssertNil(ShelfWords.moreCovers(count: 5, shown: 5))
    }

    func testOffersTheBooksYouDoNotHaveAndSaysWhatItAdded() {
        XCTAssertEqual(ShelfWords.addMissingLabel(4), "Add 4 to Want to read")
        XCTAssertEqual(ShelfWords.addMissingLabel(1), "Add 1 to Want to read")
        XCTAssertNil(ShelfWords.addMissingLabel(0))
        XCTAssertNil(ShelfWords.addMissingLabel(nil))
        XCTAssertEqual(ShelfWords.addedMissingText(4), "Added 4 books to Want to read.")
        XCTAssertEqual(ShelfWords.addedMissingText(1), "Added 1 book to Want to read.")
        XCTAssertEqual(ShelfWords.addedMissingText(0), "They're all in your library already.")
    }

    func testMarksWhereEachBookStandsInYourOwnLibrary() {
        XCTAssertEqual(ShelfWords.mark(SharedShelf.Book.Mine(status: "finished", percent: 100)), "Read")
        XCTAssertEqual(ShelfWords.mark(SharedShelf.Book.Mine(status: "reading", percent: 41)), "Reading, 41%")
        XCTAssertEqual(ShelfWords.mark(SharedShelf.Book.Mine(status: "want_to_read", percent: 0)), "On your list")
        XCTAssertEqual(ShelfWords.mark(SharedShelf.Book.Mine(status: "did_not_finish", percent: 30)), "Set aside")
        XCTAssertNil(ShelfWords.mark(nil))
    }

    func testNamesWhoTheLibrarysSettingLetsIn() {
        XCTAssertEqual(ShelfWords.libraryAudience("everyone"), "Everyone on Book Worms")
        XCTAssertEqual(ShelfWords.libraryAudience("friends_and_clubs"), "Friends and clubmates")
        XCTAssertEqual(ShelfWords.libraryAudience("friends"), "Friends")
        XCTAssertEqual(ShelfWords.libraryAudience("only_me"), "Only me")
        XCTAssertEqual(ShelfWords.libraryAudience(nil), "Friends and clubmates")
        // A shelf nobody else can open has nothing to share.
        XCTAssertTrue(ShelfWords.closed(.private, librarySetting: "everyone"))
        XCTAssertTrue(ShelfWords.closed(.library, librarySetting: "only_me"))
        XCTAssertFalse(ShelfWords.closed(.link, librarySetting: "only_me"))
        XCTAssertFalse(ShelfWords.closed(.library, librarySetting: nil))
    }

    func testSumsUpASharedShelfForItsOwner() {
        XCTAssertNil(ShelfWords.sharedStatusText(day: nil, cheers: 4, replies: 2, copies: nil))
        XCTAssertEqual(ShelfWords.sharedStatusText(day: "Dec 27", cheers: 4, replies: 2, copies: SharedShelf.Copies(count: 1, latestName: "Maya Lopez")),
                       "Shared Dec 27. 4 cheers, 2 replies, and Maya saved a copy.")
        XCTAssertEqual(ShelfWords.sharedStatusText(day: "Dec 27", cheers: 0, replies: 1, copies: SharedShelf.Copies(count: 3, latestName: "Maya")),
                       "Shared Dec 27. 1 reply, and 3 friends saved a copy.")
        XCTAssertEqual(ShelfWords.sharedStatusText(day: "Dec 27", cheers: 1, replies: 0, copies: SharedShelf.Copies(count: 0, latestName: nil)), "Shared Dec 27. 1 cheer.")
        XCTAssertEqual(ShelfWords.sharedStatusText(day: "Dec 27", cheers: 0, replies: 0, copies: nil), "Shared Dec 27.")
    }

    func testWritesTheMessageAShelfGoesToOneFriendWith() {
        XCTAssertEqual(ShelfWords.message(name: "Cozy fantasy", url: "https://bookworms.live/shelves/s1"), #"My shelf "Cozy fantasy": https://bookworms.live/shelves/s1"#)
    }

    func testTheMoveMenuOnlyOffersWhatCanHappen() {
        XCTAssertTrue(ShelfWords.moves(from: 0, count: 1) == (up: false, down: false))
        XCTAssertTrue(ShelfWords.moves(from: 0, count: 3) == (up: false, down: true))
        XCTAssertTrue(ShelfWords.moves(from: 1, count: 3) == (up: true, down: true))
        XCTAssertTrue(ShelfWords.moves(from: 2, count: 3) == (up: true, down: false))
        XCTAssertEqual(ShelfWords.moved(["a", "b", "c"], from: 2, to: 0), ["c", "a", "b"])
        XCTAssertEqual(ShelfWords.moved(["a", "b", "c"], from: 0, to: 2), ["b", "c", "a"])
        XCTAssertEqual(ShelfWords.moved(["a", "b", "c"], from: 1, to: 1), ["a", "b", "c"])
        XCTAssertEqual(ShelfWords.moved(["a", "b", "c"], from: 0, to: 3), ["a", "b", "c"])
    }

    /// Rows of different heights: a held one goes past a neighbor once over half of it.
    func testAHeldRowGoesWhereItIsOverHalfOfTheNext() {
        let tall: [CGFloat] = [60, 140, 80, 60]
        XCTAssertEqual(RowPlaces.place(from: 0, moved: 0, heights: tall), 0)
        XCTAssertEqual(RowPlaces.place(from: 0, moved: 69, heights: tall), 0)
        XCTAssertEqual(RowPlaces.place(from: 0, moved: 71, heights: tall), 1)
        XCTAssertEqual(RowPlaces.place(from: 0, moved: 181, heights: tall), 2)
        XCTAssertEqual(RowPlaces.place(from: 0, moved: 900, heights: tall), 3)
        XCTAssertEqual(RowPlaces.place(from: 2, moved: -71, heights: tall), 1)
        XCTAssertEqual(RowPlaces.place(from: 2, moved: -171, heights: tall), 0)
        XCTAssertEqual(RowPlaces.place(from: 3, moved: 40, heights: tall), 3)
        XCTAssertEqual(RowPlaces.place(from: 0, moved: 50, heights: [60]), 0)
        XCTAssertTrue(RowPlaces.reach(from: 2, heights: tall) == (up: 200, down: 60))
        XCTAssertTrue(RowPlaces.reach(from: 9, heights: tall) == (up: 0, down: 0))
        // Moving the first below the third: those two close up by its height, the last stays.
        XCTAssertEqual((0 ..< 4).map { RowPlaces.shift(of: $0, from: 0, to: 2, height: 60) }, [0, -60, -60, 0])
        XCTAssertEqual((0 ..< 4).map { RowPlaces.shift(of: $0, from: 3, to: 1, height: 60) }, [0, 60, 60, 0])
    }

    /// A row picked up near the bottom and dragged up doesn't send the page the other way.
    func testThePageScrollsOnlyTowardWhereTheFingerGoes() {
        func pull(_ finger: CGFloat, from start: CGFloat) -> CGFloat { RowPlaces.pull(finger: finger, from: start, top: 100, bottom: 700) }
        XCTAssertEqual(pull(680, from: 680), 0)
        XCTAssertEqual(pull(650, from: 680), 0)
        XCTAssertEqual(pull(655, from: 400), 0.5)
        XCTAssertEqual(pull(690, from: 680), 1 - 10 / 90, accuracy: 0.001)
        XCTAssertEqual(pull(900, from: 400), 1)
        XCTAssertEqual(pull(120, from: 110), 0)
        XCTAssertEqual(pull(145, from: 680), -0.5)
        XCTAssertEqual(pull(20, from: 680), -1)
        XCTAssertEqual(pull(400, from: 680), 0)
    }

    // MARK: What went wrong, in words

    func testPutsTheDatabasesRefusalsInWords() {
        XCTAssertEqual(ShelfWords.shareError(message: "shelf_empty"), "Put a book on the shelf first. A private book doesn't count.")
        XCTAssertEqual(ShelfWords.shareError(message: "shelf_private"), "A shelf only you can see can't be shared. Change who can see it first.")
        XCTAssertEqual(ShelfWords.shareError(message: nil), "Couldn't share the shelf. Try again.")

        XCTAssertEqual(ShelfWords.replyError(message: "shelf_reply_rate_limit"), "You've written a lot of replies today. Try again tomorrow.")
        XCTAssertEqual(ShelfWords.replyError(message: "shelf not found"), "That shelf isn't there anymore.")
        XCTAssertEqual(ShelfWords.replyError(message: #"violates check constraint "shelf_replies_body_length""#), "Replies can be 1,000 characters at most.")
        XCTAssertEqual(ShelfWords.replyError(message: "anything else"), "Couldn't post your reply. Try again.")

        XCTAssertEqual(ShelfWords.suggestionError(message: #"duplicate key value violates unique constraint "shelf_suggestions_once""#, ownerFirstName: "Priya"),
                       "You've suggested that one already. Priya decides whether it goes on.")
        XCTAssertEqual(ShelfWords.suggestionError(message: "shelf_suggestion_on_shelf", ownerFirstName: "Priya"), "That book is on the shelf already.")
        XCTAssertEqual(ShelfWords.suggestionError(message: "shelf_suggestion_rate_limit", ownerFirstName: "Priya"), "You've made a lot of suggestions today. Try again tomorrow.")
        XCTAssertEqual(ShelfWords.suggestionError(message: "shelf_suggestion_full", ownerFirstName: "Priya"), "Priya has a lot of suggestions to look at. Try again later.")
        XCTAssertEqual(ShelfWords.suggestionError(message: "shelf_suggestions_note", ownerFirstName: "Priya"), "Keep the reason under 280 characters.")
        XCTAssertEqual(ShelfWords.suggestionError(message: "shelf not found", ownerFirstName: "Priya"), "That shelf isn't there anymore.")
        XCTAssertEqual(ShelfWords.suggestionError(message: nil, ownerFirstName: "Priya"), "Couldn't send your suggestion. Try again.")

        XCTAssertEqual(ShelfWords.copyError(message: "You can have up to 100 shelves"), "You can have up to 100 shelves. Delete one to save a copy.")
        XCTAssertEqual(ShelfWords.copyError(message: "shelf_copy_name"), "Rename one of your copies of this shelf first.")
        XCTAssertEqual(ShelfWords.copyError(message: nil), "Couldn't save a copy. Try again.")
    }

    // MARK: Notifications

    func testNotificationsReadLikeTheWebsite() throws {
        func note(_ kind: String, _ data: String) throws -> AppNotification {
            try JSONDecoder().decode(AppNotification.self, from: Data(#"{"id":"00000000-0000-4000-8000-0000000000d1","kind":"\#(kind)","club_id":null,"subject_id":"\#(shelfId)","data":\#(data),"created_at":"2026-12-28T10:00:00+00:00","updated_at":"2026-12-28T10:00:00+00:00","read_at":null}"#.utf8))
        }
        let id = try XCTUnwrap(UUID(uuidString: shelfId))
        let base = #""collection_id":"\#(shelfId)","shelf_name":"Cozy fantasy","owner_id":"\#(priya)","owner_name":"Priya""#

        let yours = try note("shelf_reply", #"{"actor_name":"Sam","actor_ids":["\#(sam)"],\#(base),"yours":true,"snippet":"No Goblin Emperor?"}"#)
        XCTAssertEqual(yours.text().title, "Sam replied on your shelf Cozy fantasy")
        XCTAssertEqual(yours.text().body, "No Goblin Emperor?")
        XCTAssertEqual(yours.destination, .shelf(id, replies: true))

        let several = try note("shelf_reply", #"{"actor_name":"Sam","actor_ids":["\#(sam)","jo","ana"],"count":3,\#(base),"yours":true,"snippet":"No Goblin Emperor?"}"#)
        XCTAssertEqual(several.text().title, "Sam and 2 others replied on your shelf Cozy fantasy")
        XCTAssertNil(several.text().body)

        // Somebody else who wrote in the thread hears whose shelf it is.
        let also = try note("shelf_reply", #"{"actor_name":"Sam","actor_ids":["\#(sam)"],\#(base),"yours":false}"#)
        XCTAssertEqual(also.text().title, "Sam also replied on Priya's shelf Cozy fantasy")
        let theirs = try note("shelf_reply", #"{"actor_name":"Priya","actor_ids":["\#(priya)"],\#(base),"yours":false}"#)
        XCTAssertEqual(theirs.text().title, "Priya replied on their shelf Cozy fantasy")

        let one = try note("shelf_suggestion", #"{"actor_name":"Sam","actor_ids":["\#(sam)"],\#(base),"book_title":"The Goblin Emperor","snippet":"All kindness and court gossip."}"#)
        XCTAssertEqual(one.text().title, "Sam suggested a book for your shelf Cozy fantasy")
        XCTAssertEqual(one.text().body, "The Goblin Emperor. All kindness and court gossip.")
        XCTAssertEqual(one.destination, .shelf(id, replies: false))
        let bare = try note("shelf_suggestion", #"{"actor_name":"Sam","actor_ids":["\#(sam)"],\#(base),"book_title":"The Goblin Emperor"}"#)
        XCTAssertEqual(bare.text().body, "The Goblin Emperor")
        let three = try note("shelf_suggestion", #"{"actor_name":"Sam","actor_ids":["\#(sam)"],"count":3,\#(base),"book_title":"Babel"}"#)
        XCTAssertEqual(three.text().title, "Sam suggested 3 books for your shelf Cozy fantasy")
        XCTAssertNil(three.text().body)
        let two = try note("shelf_suggestion", #"{"actor_name":"Sam","actor_ids":["\#(sam)","jo"],"count":2,\#(base)}"#)
        XCTAssertEqual(two.text().title, "Sam and 1 other suggested books for your shelf Cozy fantasy")

        let added = try note("shelf_suggestion_added", #"{"actor_name":"Priya","actor_ids":["\#(priya)"],\#(base),"book_title":"The Goblin Emperor","number":13}"#)
        XCTAssertEqual(added.text().title, "Priya added your suggestion to Cozy fantasy")
        XCTAssertEqual(added.text().body, "The Goblin Emperor is number 13.")
        XCTAssertEqual(added.destination, .shelf(id, replies: false))
        let unnumbered = try note("shelf_suggestion_added", #"{"actor_name":"Priya",\#(base),"book_title":"The Goblin Emperor","number":null}"#)
        XCTAssertEqual(unnumbered.text().body, "The Goblin Emperor is on the shelf now.")

        let copied = try note("shelf_copied", #"{"actor_name":"Sam","actor_ids":["\#(sam)"],\#(base)}"#)
        XCTAssertEqual(copied.text().title, "Sam saved a copy of your shelf Cozy fantasy")
        XCTAssertEqual(copied.destination, .shelf(id, replies: false))
        let copiedTwice = try note("shelf_copied", #"{"actor_name":"Sam","actor_ids":["\#(sam)","jo"],\#(base)}"#)
        XCTAssertEqual(copiedTwice.text().title, "Sam and 1 other saved a copy of your shelf Cozy fantasy")

        let cheer = try note("cheer", #"{"actor_name":"Sam","emoji":"party",\#(base)}"#)
        XCTAssertEqual(cheer.text().title, "🎉 Sam cheered your shelf Cozy fantasy")
        XCTAssertNil(cheer.text().body)
        XCTAssertEqual(cheer.destination, .shelf(id, replies: false))

        // A shelf that has since gone still reads, and leads to Friend activity.
        let gone = try note("shelf_copied", #"{"actor_name":"Sam"}"#)
        XCTAssertEqual(gone.text().title, "Sam saved a copy of your shelf a shelf")
        XCTAssertEqual(gone.destination, .cheers)

        let report = try note("report", #"{"subject_type":"shelf_reply","reason":"spam"}"#)
        XCTAssertEqual(report.text().title, "New report about a reply under a shelf")
    }

    func testCheersOnAShelfGroupByTheShelf() throws {
        func onShelf(_ emoji: String, at: String) throws -> CheerReceived {
            let json = """
            {"id":"\(UUID().uuidString)","emoji":"\(emoji)","created_at":"\(at)","from":{"id":"\(UUID().uuidString)","username":"u","display_name":"Gavin Hart","avatar_url":null},"event":null,"achievement":null,"copy":null,"shelf":{"id":"\(shelfId.uppercased())","name":"Cozy fantasy"}}
            """
            return try JSONDecoder().decode(CheerReceived.self, from: Data(json.utf8))
        }
        let groups = CheerHistory.group([try onShelf("clap", at: "2026-12-27T10:00:00Z"), try onShelf("fire", at: "2026-12-28T10:00:00Z")])
        // Lowercase, as the website writes a shelf's id.
        XCTAssertEqual(groups.map(\.id), ["s:\(shelfId)"])
        XCTAssertEqual(groups.first?.cheers, [.clap, .fire])
        XCTAssertEqual(groups.first?.latest.shelf?.name, "Cozy fantasy")
    }
}
