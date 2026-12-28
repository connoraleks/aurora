@testable import Aurora
import XCTest

/// Lending book files in a club: the words (the website's src/domain/book-lending.test.ts has the
/// same cases), when a book stays closed, and which book a file is.
final class BookLendingTests: XCTestCase {
    private let me = UUID(), ana = UUID(), book = UUID()
    private let now = Timestamp.date("2027-01-10T12:00:00Z")!
    private let later = "2027-01-17T12:00:00Z"

    private func file(owner: UUID? = nil, format: BookLending.Format = .ebook, readers: [BookLending.Reader] = [], request: BookLending.MyRequest? = nil,
                      requests: [BookLending.Request]? = nil) -> BookLending.File {
        BookLending.File(id: UUID(), format: format, free: readers.isEmpty, ownerId: owner ?? ana, readers: readers, myRequest: request, requests: requests,
                         book: .init(id: book, title: "Dune", authors: ["Frank Herbert"], publishedYear: nil, coverUrl: nil))
    }

    private func reader(_ name: String? = "Sage", id: UUID? = UUID(), until: String? = nil, wanted: Bool = false) -> BookLending.Reader {
        BookLending.Reader(userId: id, name: name, offlineUntil: until, isWanted: wanted)
    }

    // MARK: Words

    /// The copies of one book in one format.
    private func all(_ files: BookLending.File...) -> BookLending.Copies { BookLending.copies(files, me: me)[0] }

    func testHowABookStands() {
        let day = Timestamp.short(later)
        func says(_ files: BookLending.File...) -> String { BookLending.copiesText(BookLending.copies(files, me: me)[0], me: me) }
        XCTAssertEqual(says(file()), "Free to open")
        XCTAssertEqual(says(file(readers: [reader()])), "Sage has this open")
        XCTAssertEqual(says(file(readers: [reader(until: later)])), "Sage has it offline until \(day)")
        // Everyone who shares it adds a copy.
        XCTAssertEqual(says(file(readers: [reader()]), file(owner: UUID()), file(owner: UUID())), "2 of 3 copies free")
        XCTAssertEqual(says(file(readers: [reader()]), file(owner: UUID(), readers: [reader()])), "All 2 copies are in use")
        XCTAssertEqual(says(file(), file(owner: UUID(), readers: [reader("Me", id: me)])), "You have this open")
        // Somebody whose reading you may not see has no name here.
        XCTAssertEqual(says(file(readers: [reader(nil, id: nil)])), "Someone has this open")
        XCTAssertEqual(BookLending.readerText(reader(until: later, wanted: true), me: me), "Sage has it offline until \(day), asked back")
    }

    func testWhoseCopiesTheyAre() {
        let leo = UUID(), priya = UUID(), sage = UUID(), own = file(owner: me)
        let names = [ana: "Ana", leo: "Leo", priya: "Priya", sage: "Sage"]
        func says(_ copies: BookLending.Copies) -> String { BookLending.ownersText(copies) { names[$0] ?? "?" } }
        XCTAssertEqual(says(all(own)), "Yours")
        XCTAssertEqual(says(all(file())), "From Ana")
        XCTAssertEqual(says(all(file(), own)), "From you and Ana")
        XCTAssertEqual(says(all(file(), file(owner: leo), file(owner: priya), file(owner: sage))), "From Ana, Leo and 2 more")
    }

    func testTheOthersWhenOneLineCannotNameThem() {
        let sage = reader(), mine = reader("Me", id: me)
        func others(_ copies: BookLending.Copies) -> [BookLending.Reader] { BookLending.otherReaders(copies, me: me).map(\.reader) }
        XCTAssertEqual(others(all(file(readers: [sage]))), [])
        XCTAssertEqual(others(all(file(readers: [sage]), file(owner: UUID(), readers: [mine]))), [sage])
        XCTAssertEqual(others(all(file(owner: me, readers: [sage]))), [sage])
    }

    func testWhoseCopyOpensAndWhoIsAskedForDays() {
        let mine = reader("Me", id: me)
        let busy = file(readers: [reader()]), free = file(owner: UUID()), open = file(owner: UUID(), readers: [mine])
        let no = file(owner: UUID(), request: .init(days: 3, status: .declined))
        let asked = file(owner: UUID(), readers: [reader()], request: .init(days: 3, status: .asked))
        let away = file(owner: UUID(), readers: [reader("Me", id: me, until: later)])
        XCTAssertEqual(BookLending.copyToOpen(all(busy, free, open), me: me)?.id, open.id)
        XCTAssertEqual(BookLending.copyToOpen(all(busy, free), me: me)?.id, free.id)
        XCTAssertNil(BookLending.copyToOpen(all(busy), me: me))
        func pick(_ files: BookLending.File...) -> UUID? { BookLending.copyToAskFor(files, me: me)?.id }
        XCTAssertEqual(pick(no, busy, free, open, asked, away), away.id)
        XCTAssertEqual(pick(no, busy, free, open, asked), asked.id)
        XCTAssertEqual(pick(no, busy, free, open), open.id)
        XCTAssertEqual(pick(no, busy, free), free.id)
        XCTAssertEqual(pick(no, busy), busy.id)
        XCTAssertEqual(pick(no), no.id)
    }

    func testTheLabelOnTheShelf() {
        let day = Timestamp.short(later)
        XCTAssertEqual(BookLending.label([file()], me: me), "Borrow")
        XCTAssertEqual(BookLending.label([file(), file(readers: [reader("Me", id: me, until: later)])], me: me), "Yours until \(day)")
        XCTAssertEqual(BookLending.label([file(owner: me, requests: [])], me: me), "You share this")
        XCTAssertEqual(BookLending.label([file(owner: me, requests: [.init(id: UUID(), userId: UUID(), name: "Leo", days: 3)])], me: me), "1 request")
        XCTAssertEqual(BookLending.label([file(readers: [reader(until: later)])], me: me), "Offline until \(day)")
        XCTAssertEqual(BookLending.label([file(readers: [reader()])], me: me), "In use")
        // One you share is one you have. A clubmate's audiobook of it is another matter.
        XCTAssertFalse(BookLending.canBorrow([file(owner: me), file()], me: me))
        XCTAssertEqual(BookLending.label([file(owner: me), file()], me: me), "You share this")
        XCTAssertTrue(BookLending.canBorrow([file(owner: me), file(format: .audiobook)], me: me))
    }

    func testTheClubsReadSaysItCanBeBorrowed() {
        XCTAssertEqual(ClubLibrary.clubReadLabel("Dune", mine: nil, canBorrow: true).second, .text("Borrow"))
        XCTAssertEqual(ClubLibrary.clubReadLabel("Dune", mine: nil, files: .init(ebook: true), canBorrow: true).second, .text("Read"))
    }

    func testAskingForDaysOffline() {
        XCTAssertEqual(BookLending.requestText("Leo", days: 1), "Leo asks to borrow this for 1 day, offline.")
        XCTAssertEqual(BookLending.yesMeans(copies: 1, name: "Leo"), "If you say yes, you can't open it yourself while Leo has it.")
        XCTAssertEqual(BookLending.yesMeans(copies: 2, name: "Leo"), "If you say yes, your copy is out while Leo has it. You can open it only when somebody else's is free.")
        XCTAssertEqual(BookLending.myRequestText(.init(days: 3, status: .asked), owner: "Ana"), "You asked Ana for 3 days. Waiting for an answer.")
        XCTAssertEqual(BookLending.myRequestText(.init(days: 3, status: .allowed), owner: "Ana"), "Ana said yes to 3 days. They start when you save it, within a week.")
        XCTAssertEqual(BookLending.myRequestText(.init(days: 3, status: .declined), owner: "Ana"), "Ana said not this time. You can ask again tomorrow.")
    }

    func testWhatYouShare() {
        func shared(_ format: BookLending.Format, clubs: [String]) -> String {
            BookLending.sharedText(.init(id: UUID(), title: "Dune", format: format, clubs: clubs, paused: nil))
        }
        XCTAssertEqual(shared(.ebook, clubs: ["Early Birds"]), "Ebook · Early Birds")
        XCTAssertEqual(shared(.audiobook, clubs: ["Early Birds", "Night Owls"]), "Audiobook · Early Birds, Night Owls")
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

    func testYourOwnWaitsOnlyWhileItIsOffline() {
        func lent(_ readers: BookLending.Reader...) -> BookLending.Lent { .init(fileId: UUID(), cloudKey: UUID(), bookId: book, format: .ebook, readers: readers) }
        let away = reader(until: later)
        XCTAssertTrue(BookLending.isOut(lent(away), now: now))
        // Just open: yours closes theirs.
        XCTAssertFalse(BookLending.isOut(lent(reader()), now: now))
        // Their days ended since we were told.
        XCTAssertFalse(BookLending.isOut(lent(away), now: Timestamp.date(later)!))
    }

    func testWhichOfYourBooksIsShared() {
        var own = LocalBook(away: PlaceBook(id: PlaceKey(kind: .homeServer, id: UUID()).ref("a"), title: "Dune", format: .ebook))
        own.auroraBookId = book
        func mine(_ format: BookLending.Format) -> BookLending.Mine { .init(canLend: true, lent: [.init(fileId: UUID(), cloudKey: UUID(), bookId: book, format: format, readers: [])]) }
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
        {"can_lend": true, "files": [{"id": "\(UUID())", "format": "comic", "free": false, "owner_id": "\(ana)", "shared_at": "2027-01-01T00:00:00Z",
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
         "lent": [{"file_id": "\(UUID())", "cloud_key": "\(ana)", "book_id": "\(book)", "format": "ebook",
           "readers": [{"user_id": "\(ana)", "name": "Ana", "offline_until": "\(later)", "wanted": true}]}]}
        """
        let told = try JSONDecoder().decode(BookLending.Mine.self, from: Data(mine.utf8))
        XCTAssertEqual(told.lent.first?.cloudKey, ana)
        XCTAssertEqual(told.offline.first?.keep, false)
        XCTAssertEqual(told.lent.first?.readers.first?.isWanted, true)

        func answer(_ json: String) throws -> BookLending.Answer { try JSONDecoder().decode(BookLending.Answer.self, from: Data(json.utf8)) }
        XCTAssertEqual(try answer(#"{"open": true, "file_id": "\#(ana)", "owner": "Ana", "url": "https://www.icloud.com/share/0ab#x"}"#),
                       .init(isOpen: true, address: URL(string: "https://www.icloud.com/share/0ab#x"), fileId: ana, owner: "Ana"))
        XCTAssertEqual(try answer(#"{"open": true, "url": null}"#), .init(isOpen: true))
        XCTAssertEqual(try answer(#"{"open": false, "why": "other_phone", "readers": []}"#), .init(isOpen: false, why: .otherPhone, readers: []))
    }
}
