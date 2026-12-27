@testable import Aurora
import XCTest

/// Lending book files in a club: the words (the website's src/domain/book-lending.test.ts has the
/// same cases), when a book stays closed, and what the computer is still missing from iCloud.
final class BookLendingTests: XCTestCase {
    private let me = UUID(), ana = UUID(), book = UUID()
    private let now = Timestamp.date("2027-01-10T12:00:00Z")!
    private let later = "2027-01-17T12:00:00Z"

    private func file(owner: UUID? = nil, copies: Int = 1, free: Int = 1, backBy: String? = nil, loan: BookLending.File.MyLoan? = nil,
                      loans: [BookLending.Borrower]? = nil) -> BookLending.File {
        BookLending.File(id: UUID(), format: .ebook, copies: copies, free: free, ownerId: owner ?? ana, backBy: backBy, myLoan: loan, loans: loans,
                         book: .init(id: book, title: "Dune", authors: ["Frank Herbert"], publishedYear: nil, coverUrl: nil))
    }

    private func borrower(_ name: String = "Leo", recalled: Bool = false) -> BookLending.Borrower {
        BookLending.Borrower(id: UUID(), userId: UUID(), name: name, dueAt: later, isRecalled: recalled)
    }

    // MARK: Words

    func testCopies() {
        let day = Timestamp.short(later)
        XCTAssertEqual(BookLending.copiesText(copies: 1, free: 1, backBy: nil), "1 copy, free now")
        XCTAssertEqual(BookLending.copiesText(copies: 3, free: 2, backBy: later), "2 of 3 copies free")
        XCTAssertEqual(BookLending.copiesText(copies: 1, free: 0, backBy: later), "Out until \(day)")
        XCTAssertEqual(BookLending.copiesText(copies: 2, free: 0, backBy: later), "All 2 out until \(day)")
        XCTAssertEqual(BookLending.copiesText(copies: 1, free: 0, backBy: nil), "With its owner")
        XCTAssertEqual(BookLending.myCopiesText(copies: 1, free: 0, backBy: nil), "with you while you read it")
        XCTAssertEqual(BookLending.myCopiesText(copies: 3, free: 2, backBy: later), "2 of 3 copies free")
    }

    func testTheLabelOnTheShelf() {
        let day = Timestamp.short(later)
        XCTAssertEqual(BookLending.label([file()], me: me), "Borrow")
        XCTAssertEqual(BookLending.label([file(free: 0, loan: .init(id: UUID(), dueAt: later, isOpen: true)), file()], me: me), "Yours until \(day)")
        XCTAssertEqual(BookLending.label([file(owner: me, loans: [])], me: me), "You share this")
        XCTAssertEqual(BookLending.label([file(owner: me, free: 0, loans: [borrower()])], me: me), "Yours, 1 out")
        XCTAssertEqual(BookLending.label([file(free: 0, backBy: later)], me: me), "Out until \(day)")
        XCTAssertEqual(BookLending.label([file(free: 0)], me: me), "With its owner")
        // Yours has nothing to borrow for you, but a clubmate's may.
        XCTAssertFalse(BookLending.canBorrow([file(owner: me)], me: me))
        XCTAssertTrue(BookLending.canBorrow([file(owner: me), file()], me: me))
    }

    func testTheClubsReadSaysItCanBeBorrowed() {
        XCTAssertEqual(ClubLibrary.clubReadLabel("Dune", mine: nil, canBorrow: true).second, .text("Borrow"))
        XCTAssertEqual(ClubLibrary.clubReadLabel("Dune", mine: nil, files: .init(ebook: true), canBorrow: true).second, .text("Read"))
    }

    func testWhoHasIt() {
        XCTAssertEqual(borrower().text, "Until \(Timestamp.short(later))")
        XCTAssertEqual(borrower(recalled: true).text, "Asked back, by \(Timestamp.short(later))")
    }

    func testRefusalsInWords() {
        XCTAssertEqual(BookLending.explained("all_out"), "Someone just took the last copy. Try again when one is back.")
        XCTAssertNil(BookLending.explained("connection reset"))
    }

    // MARK: Whether a book may be opened

    private func borrowed(_ loan: UUID) -> LocalBook { LocalBook(away: PlaceBook(id: PlaceKey.loans.ref(loan.uuidString), title: "Dune", format: .ebook)) }

    private func loan(_ id: UUID, open: Bool = true, due: String? = nil) -> BookLending.Loan {
        BookLending.Loan(id: id, bookId: book, format: .ebook, title: "Dune", authors: [], ownerName: "Ana", dueAt: due ?? later, isOpen: open)
    }

    func testABorrowedBookOpensUntilItsLastDay() {
        let id = UUID()
        var mine = BookLending.Mine(canLend: true, loans: [loan(id)])
        XCTAssertNil(BookLending.hold(borrowed(id), mine, now: now))
        // With or without a connection.
        XCTAssertEqual(BookLending.hold(borrowed(id), mine, now: Timestamp.date(later)!), .returned)
        mine.loans[0].isOpen = false
        XCTAssertEqual(BookLending.hold(borrowed(id), mine, now: now), .returned)
        XCTAssertEqual(BookLending.hold(borrowed(UUID()), mine, now: now), .returned)
    }

    func testYourOwnWaitsWhileEveryCopyIsOut() {
        var own = LocalBook(away: PlaceBook(id: PlaceKey(kind: .computer, id: UUID()).ref("a"), title: "Dune", format: .ebook))
        own.auroraBookId = book
        let leo = borrower()
        func mine(copies: Int, out: Int, format: BookLending.Format = .ebook) -> BookLending.Mine {
            BookLending.Mine(canLend: true, lent: [.init(bookId: book, format: format, copies: copies, out: out, backBy: later, loans: [leo])])
        }
        XCTAssertEqual(BookLending.hold(own, mine(copies: 1, out: 1), now: now), .lentOut([leo]))
        XCTAssertNil(BookLending.hold(own, mine(copies: 2, out: 1), now: now))
        XCTAssertNil(BookLending.hold(own, mine(copies: 1, out: 0), now: now))
        // The audiobook is another copy.
        XCTAssertNil(BookLending.hold(own, mine(copies: 1, out: 1, format: .audiobook), now: now))
        // Its last day passed since we were told.
        XCTAssertNil(BookLending.hold(own, mine(copies: 1, out: 1), now: Timestamp.date(later)!))
        own.auroraBookId = nil
        XCTAssertNil(BookLending.hold(own, mine(copies: 1, out: 1), now: now))
    }

    // MARK: iCloud books for the computer

    /// As home-server/lend.mjs tidies them.
    func testNamesOnTheComputer() {
        XCTAssertEqual(BookLending.copyName("Comics/Saga: 012?.cbz"), "Comics Saga  012 .cbz")
        XCTAssertEqual(BookLending.copyName("..hidden.epub"), "hidden.epub")
        XCTAssertEqual(BookLending.copyName("Café 🙂.epub"), "Café 🙂.epub")
        let long = BookLending.copyName(String(repeating: "a", count: 300) + ".epub")
        XCTAssertEqual(long.utf16.count, 180)
        XCTAssertTrue(long.hasSuffix(".epub"))
    }

    func testOnlyWhatTheComputerIsMissing() {
        let files = [CloudFile(path: "Big.cbz", size: 900), CloudFile(path: "Small.epub", size: 10), CloudFile(path: "There.epub", size: 20), CloudFile(path: "Changed.epub", size: 30)]
        XCTAssertEqual(BookLending.toCopy(files, have: ["There.epub": 20, "Changed.epub": 29]).map(\.path), ["Small.epub", "Changed.epub", "Big.cbz"])
    }

    // MARK: Which book a file is

    func testTheBookAFileIs() throws {
        let entries = [try entry("Dune", by: "Frank Herbert"), try entry("Emma", by: "Jane Austen")]
        let file = PlaceBook(id: PlaceKey(kind: .computer, id: UUID()).ref("k"), title: "Dune", authors: ["Frank Herbert"], format: .ebook)
        XCTAssertEqual(BookLending.entry(for: file, cloudName: nil, entries: entries, library: [])?.id, entries[0].id)
        // What the reader joined it to wins over what it's called.
        var joined = LocalBook(away: file)
        joined.shelfEntryId = entries[1].id
        XCTAssertEqual(BookLending.entry(for: file, cloudName: nil, entries: entries, library: [joined])?.id, entries[1].id)
        // The same file in iCloud.
        joined.sourceKey = nil
        joined.cloudPath = "Old: name.epub"
        let unnamed = PlaceBook(id: file.id, title: "scan0001", format: .ebook)
        XCTAssertEqual(BookLending.entry(for: unnamed, cloudName: "Old  name.epub", entries: entries, library: [joined])?.id, entries[1].id)
        XCTAssertNil(BookLending.entry(for: unnamed, cloudName: nil, entries: entries, library: [joined]))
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
        {"can_lend": true, "files": [{"id": "\(UUID())", "format": "comic", "copies": 2, "free": 1, "owner_id": "\(ana)", "shared_at": "2027-01-01T00:00:00Z", "back_by": null,
          "my_loan": {"id": "\(UUID())", "due_at": "\(later)", "open": true}, "loans": null,
          "book": {"id": "\(book)", "title": "Saga", "authors": ["B. K. V."], "published_year": 2012, "cover_url": null}}]}
        """
        let found = try JSONDecoder().decode(BookLending.ClubFiles.self, from: Data(files.utf8))
        XCTAssertTrue(found.canLend)
        XCTAssertEqual(found.files[0].format, .comic)
        XCTAssertEqual(found.files[0].myLoan?.isOpen, true)
        let mine = """
        {"can_lend": true, "servers": [{"id": "\(UUID())", "name": "Study", "reaches_out": false}], "loans": [{"id": "\(UUID())", "book_id": "\(book)", "format": "ebook",
          "title": "Dune", "authors": [], "owner_name": "Ana", "due_at": "\(later)", "open": false}],
         "lent": [{"book_id": "\(book)", "format": "ebook", "copies": 1, "out": 1, "back_by": "\(later)", "loans": [{"id": "\(UUID())", "user_id": "\(ana)", "name": "Ana", "due_at": "\(later)", "recalled": true}]}]}
        """
        let told = try JSONDecoder().decode(BookLending.Mine.self, from: Data(mine.utf8))
        XCTAssertEqual(told.computers.first?.name, "Study")
        XCTAssertEqual(told.lent.first?.loans.first?.isRecalled, true)
    }
}
