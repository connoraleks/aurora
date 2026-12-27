@testable import Aurora
import XCTest

/// Lending book files in a club: the words (the website's src/domain/book-lending.test.ts has the
/// same cases), when a book stays closed, and which book a file is.
final class BookLendingTests: XCTestCase {
    private let me = UUID(), ana = UUID(), book = UUID()
    private let now = Timestamp.date("2027-01-10T12:00:00Z")!
    private let later = "2027-01-17T12:00:00Z"

    private func file(owner: UUID? = nil, copies: Int = 1, free: Int = 1, readers: [BookLending.Reader] = [], request: BookLending.MyRequest? = nil,
                      requests: [BookLending.Request]? = nil) -> BookLending.File {
        BookLending.File(id: UUID(), format: .ebook, copies: copies, free: free, ownerId: owner ?? ana, readers: readers, myRequest: request, requests: requests,
                         book: .init(id: book, title: "Dune", authors: ["Frank Herbert"], publishedYear: nil, coverUrl: nil))
    }

    private func reader(_ name: String? = "Sage", id: UUID? = UUID(), until: String? = nil, wanted: Bool = false) -> BookLending.Reader {
        BookLending.Reader(userId: id, name: name, offlineUntil: until, isWanted: wanted)
    }

    // MARK: Words

    func testHowACopyStands() {
        let day = Timestamp.short(later)
        XCTAssertEqual(BookLending.copiesText(file(), me: me), "Free to open")
        XCTAssertEqual(BookLending.copiesText(file(copies: 3, free: 2, readers: [reader()]), me: me), "2 of 3 copies free")
        XCTAssertEqual(BookLending.copiesText(file(free: 0, readers: [reader()]), me: me), "Sage has this open")
        XCTAssertEqual(BookLending.copiesText(file(free: 0, readers: [reader(until: later)]), me: me), "Sage has it offline until \(day)")
        XCTAssertEqual(BookLending.copiesText(file(copies: 2, free: 0, readers: [reader(), reader()]), me: me), "All 2 copies are in use")
        XCTAssertEqual(BookLending.copiesText(file(copies: 2, free: 1, readers: [reader("Me", id: me)]), me: me), "You have this open")
        // Somebody whose reading you may not see has no name here.
        XCTAssertEqual(BookLending.copiesText(file(free: 0, readers: [reader(nil, id: nil)]), me: me), "Someone has this open")
        XCTAssertEqual(BookLending.readerText(reader(until: later, wanted: true), me: me), "Sage has it offline until \(day), asked back")
    }

    func testTheOthersWhenOneLineCannotNameThem() {
        let sage = reader(), mine = reader("Me", id: me)
        XCTAssertEqual(BookLending.otherReaders(file(free: 0, readers: [sage]), me: me), [])
        XCTAssertEqual(BookLending.otherReaders(file(copies: 2, free: 0, readers: [sage, mine]), me: me), [sage])
        XCTAssertEqual(BookLending.otherReaders(file(owner: me, free: 0, readers: [sage]), me: me), [sage])
    }

    func testTheLabelOnTheShelf() {
        let day = Timestamp.short(later)
        XCTAssertEqual(BookLending.label([file()], me: me), "Borrow")
        XCTAssertEqual(BookLending.label([file(), file(free: 0, readers: [reader("Me", id: me, until: later)])], me: me), "Yours until \(day)")
        XCTAssertEqual(BookLending.label([file(owner: me, requests: [])], me: me), "You share this")
        XCTAssertEqual(BookLending.label([file(owner: me, requests: [.init(id: UUID(), userId: UUID(), name: "Leo", days: 3)])], me: me), "1 request")
        XCTAssertEqual(BookLending.label([file(free: 0, readers: [reader(until: later)])], me: me), "Offline until \(day)")
        XCTAssertEqual(BookLending.label([file(free: 0, readers: [reader()])], me: me), "In use")
        // Yours has nothing to borrow for you, but a clubmate's may.
        XCTAssertFalse(BookLending.canBorrow([file(owner: me)], me: me))
        XCTAssertTrue(BookLending.canBorrow([file(owner: me), file()], me: me))
    }

    func testTheClubsReadSaysItCanBeBorrowed() {
        XCTAssertEqual(ClubLibrary.clubReadLabel("Dune", mine: nil, canBorrow: true).second, .text("Borrow"))
        XCTAssertEqual(ClubLibrary.clubReadLabel("Dune", mine: nil, files: .init(ebook: true), canBorrow: true).second, .text("Read"))
    }

    func testAskingForDaysOffline() {
        XCTAssertEqual(BookLending.requestText("Leo", days: 1), "Leo asks to borrow this for 1 day, offline.")
        XCTAssertEqual(BookLending.yesMeans(copies: 1, name: "Leo"), "If you say yes, you can't open it yourself while Leo has it.")
        XCTAssertTrue(BookLending.yesMeans(copies: 2, name: "Leo").contains("that copy is out while Leo has it"))
        XCTAssertEqual(BookLending.myRequestText(.init(days: 3, status: .asked), owner: "Ana"), "You asked Ana for 3 days. Waiting for an answer.")
        XCTAssertEqual(BookLending.myRequestText(.init(days: 3, status: .allowed), owner: "Ana"), "Ana said yes to 3 days. They start when you save it, within a week.")
        XCTAssertEqual(BookLending.myRequestText(.init(days: 3, status: .declined), owner: "Ana"), "Ana said not this time. You can ask again tomorrow.")
    }

    func testWhatYouShare() {
        func shared(_ format: BookLending.Format, copies: Int, clubs: [String]) -> String {
            BookLending.sharedText(.init(id: UUID(), title: "Dune", format: format, copies: copies, clubs: clubs, paused: nil))
        }
        XCTAssertEqual(shared(.ebook, copies: 1, clubs: ["Early Birds"]), "Ebook, 1 copy · Early Birds")
        XCTAssertEqual(shared(.audiobook, copies: 2, clubs: ["Early Birds", "Night Owls"]), "Audiobook, 2 copies · Early Birds, Night Owls")
        XCTAssertEqual(BookLending.pausedText(.private), "Nobody can open it while you keep it private.")
        XCTAssertEqual(BookLending.pausedText(.off), "Borrowing is off right now, so nobody can open it.")
    }

    func testRefusalsInWords() {
        XCTAssertEqual(BookLending.explained("said_no"), "The answer was not this time. You can ask again tomorrow.")
        XCTAssertNil(BookLending.explained("connection reset"))
    }

    func testWhyABookClosed() {
        XCTAssertEqual(BookLending.closedText(.why(.owner, []), owner: "Ana"), "Ana opened this one, so it closed here. Your place is saved.")
        XCTAssertEqual(BookLending.closedText(.why(.inUse, [reader()]), owner: "Ana"), "Sage has this open. Try again when it's free.")
        XCTAssertEqual(BookLending.closedText(.why(.inUse, [reader(), reader()]), owner: "Ana"), "All the copies are in use. Try again when it's free.")
        XCTAssertEqual(BookLending.closedText(.why(.offline, [reader(until: later)]), owner: nil), "Sage has your copy offline until \(Timestamp.short(later)), so it's closed here until then.")
        XCTAssertEqual(BookLending.closedText(.daysOver, owner: "Ana"), "Your days with this book are over. Your place and notes are saved.")
    }

    // MARK: Whether a book may be opened

    func testABookTakenOfflineOpensUntilItsDaysAreOver() {
        let id = UUID(), phone = UUID()
        let borrowed = LocalBook(away: PlaceBook(id: PlaceKey.loans.ref(id.uuidString), title: "Dune", format: .ebook))
        var mine = BookLending.Mine(canLend: true, offline: [.init(fileId: id, phone: phone, until: later, keep: true)])
        XCTAssertNotNil(BookLending.offline(borrowed, mine, phone: phone, now: now))
        // With or without a connection.
        XCTAssertNil(BookLending.offline(borrowed, mine, phone: phone, now: Timestamp.date(later)!))
        // Those days belong to another of your devices.
        XCTAssertNil(BookLending.offline(borrowed, mine, phone: UUID(), now: now))
        mine.offline[0].keep = false
        XCTAssertNil(BookLending.offline(borrowed, mine, phone: phone, now: now))
    }

    func testYourOwnWaitsOnlyWhileEveryCopyIsOffline() {
        func lent(copies: Int, _ readers: [BookLending.Reader]) -> BookLending.Lent { .init(fileId: UUID(), cloudKey: UUID(), bookId: book, format: .ebook, copies: copies, readers: readers) }
        let away = reader(until: later)
        XCTAssertTrue(BookLending.isOut(lent(copies: 1, [away]), now: now))
        XCTAssertFalse(BookLending.isOut(lent(copies: 2, [away]), now: now))
        // Just open: yours closes theirs.
        XCTAssertFalse(BookLending.isOut(lent(copies: 1, [reader()]), now: now))
        // Their days ended since we were told.
        XCTAssertFalse(BookLending.isOut(lent(copies: 1, [away]), now: Timestamp.date(later)!))
    }

    func testWhichOfYourBooksIsShared() {
        var own = LocalBook(away: PlaceBook(id: PlaceKey(kind: .homeServer, id: UUID()).ref("a"), title: "Dune", format: .ebook))
        own.auroraBookId = book
        func mine(_ format: BookLending.Format) -> BookLending.Mine { .init(canLend: true, lent: [.init(fileId: UUID(), cloudKey: UUID(), bookId: book, format: format, copies: 1, readers: [])]) }
        XCTAssertNotNil(BookLending.lent(own, mine(.ebook)))
        // The audiobook is another copy.
        XCTAssertNil(BookLending.lent(own, mine(.audiobook)))
        own.auroraBookId = nil
        XCTAssertNil(BookLending.lent(own, mine(.ebook)))
    }

    // MARK: Which book a file is

    func testTheBookAFileIs() throws {
        let entries = [try entry("Dune", by: "Frank Herbert"), try entry("Emma", by: "Jane Austen")]
        var file = LocalBook(away: PlaceBook(id: "", title: "Dune", authors: ["Frank Herbert"], format: .ebook))
        XCTAssertEqual(BookLending.entry(for: file, entries: entries)?.id, entries[0].id)
        // What the reader joined it to wins over what it's called.
        file.shelfEntryId = entries[1].id
        XCTAssertEqual(BookLending.entry(for: file, entries: entries)?.id, entries[1].id)
        XCTAssertNil(BookLending.entry(for: LocalBook(away: PlaceBook(id: "", title: "scan0001", format: .ebook)), entries: entries))
    }

    func testOnlyYourOwnBooksCanBeShared() {
        func file(_ title: String, by author: String = "Somebody", ref: String = "") -> LocalBook { LocalBook(away: PlaceBook(id: ref, title: title, authors: [author], format: .ebook)) }
        let library = [file("Emma", by: "Jane Austen"), file("Dune", by: "Frank Herbert"), file("Borrowed", ref: PlaceKey.loans.ref(UUID().uuidString))]
        XCTAssertEqual(BookLending.shareable(library, query: "").map(\.title), ["Dune", "Emma"])
        XCTAssertEqual(BookLending.shareable(library, query: "jane em").map(\.title), ["Emma"])
        XCTAssertEqual(BookLending.shareable(library, query: "borrowed"), [])
    }

    func testHowFarABookIs() {
        XCTAssertEqual(BookLending.sharingText(nil, stuck: nil), "Getting ready…")
        XCTAssertEqual(BookLending.sharingText(0.456, stuck: nil), "Going to your iCloud, 45%")
        XCTAssertEqual(BookLending.sharingText(1, stuck: nil), "Almost there…")
        XCTAssertEqual(BookLending.sharingText(0.4, stuck: "No room."), "No room.")
    }

    private func entry(_ title: String, by author: String) throws -> ShelfEntry {
        let id = UUID().uuidString
        let row: [String: Any] = [
            "id": UUID().uuidString, "book_id": id, "status": "reading", "progress_percent": 0, "review_has_spoilers": false, "moods": [String](),
            "spoiler_shield": true, "updated_at": "2026-12-24T09:00:00Z", "book": ["id": id, "title": title, "authors": [author]] as [String: Any],
        ]
        return try JSONDecoder().decode(ShelfEntry.self, from: JSONSerialization.data(withJSONObject: row))
    }

    // MARK: What the database answers

    func testReadingItsAnswers() throws {
        let files = """
        {"can_lend": true, "files": [{"id": "\(UUID())", "format": "comic", "copies": 2, "free": 1, "owner_id": "\(ana)", "shared_at": "2027-01-01T00:00:00Z",
          "readers": [{"user_id": null, "name": null, "offline_until": null, "wanted": false}], "my_request": {"days": 3, "status": "allowed"}, "requests": null,
          "book": {"id": "\(book)", "title": "Saga", "authors": ["B. K. V."], "published_year": 2012, "cover_url": null}}]}
        """
        let found = try JSONDecoder().decode(BookLending.ClubFiles.self, from: Data(files.utf8))
        XCTAssertTrue(found.canLend)
        XCTAssertEqual(found.files[0].format, .comic)
        XCTAssertEqual(found.files[0].myRequest, .init(days: 3, status: .allowed))
        XCTAssertNil(found.files[0].readers[0].name)

        let mine = """
        {"can_lend": true,
         "offline": [{"file_id": "\(UUID())", "phone": "\(UUID())", "until": "\(later)", "keep": false}],
         "lent": [{"file_id": "\(UUID())", "cloud_key": "\(ana)", "book_id": "\(book)", "format": "ebook", "copies": 1,
           "readers": [{"user_id": "\(ana)", "name": "Ana", "offline_until": "\(later)", "wanted": true}]}]}
        """
        let told = try JSONDecoder().decode(BookLending.Mine.self, from: Data(mine.utf8))
        XCTAssertEqual(told.lent.first?.cloudKey, ana)
        XCTAssertEqual(told.offline.first?.keep, false)
        XCTAssertEqual(told.lent.first?.readers.first?.isWanted, true)

        func answer(_ json: String) throws -> BookLending.Answer { try JSONDecoder().decode(BookLending.Answer.self, from: Data(json.utf8)) }
        XCTAssertEqual(try answer(#"{"open": true, "url": "https://www.icloud.com/share/0ab#x"}"#), .init(isOpen: true, address: URL(string: "https://www.icloud.com/share/0ab#x")))
        XCTAssertEqual(try answer(#"{"open": true, "url": null}"#), .init(isOpen: true))
        XCTAssertEqual(try answer(#"{"open": false, "why": "other_phone", "readers": []}"#), .init(isOpen: false, why: .otherPhone, readers: []))
    }
}
