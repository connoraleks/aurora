@testable import Aurora
import XCTest

/// The same cases as the website's src/domain/club-shelf.test.ts.
final class ClubShelfTests: XCTestCase {
    private let me = UUID(), leo = UUID(), ana = UUID(), priya = UUID(), maya = UUID()
    private let book = UUID(), other = UUID()
    private let both = ClubShelf.Editions(ebook: true, audiobook: true)
    private let ebook = ClubShelf.Editions(ebook: true)
    private let audio = ClubShelf.Editions(audiobook: true)

    private func copy(_ user: UUID? = nil, book b: UUID? = nil, status: String = "reading", percent: Double = 42, rating: Int? = nil) -> ClubShelf.Copy {
        ClubShelf.Copy(userId: user ?? me, bookId: b ?? book, status: status, progressPercent: percent, rating: rating)
    }

    func testWhatAFreeBookCanBeHadAs() {
        XCTAssertEqual([both, ebook, audio].map(\.text), ["Ebook and audiobook", "Ebook", "Audiobook"])
        XCTAssertEqual([both, ebook, audio].map(\.openText), ["Read or listen", "Read", "Listen"])
    }

    func testClubReadLabel() {
        XCTAssertEqual(ClubShelf.clubReadLabel("Dune", mine: copy()).second, .progress(42))
        XCTAssertEqual(ClubShelf.clubReadLabel("Dune", mine: copy(status: "finished", rating: 9)).second, .stars(9))
        XCTAssertEqual(ClubShelf.clubReadLabel("Dune", mine: copy(status: "finished")).second, .text("You finished it"))
        XCTAssertEqual(ClubShelf.clubReadLabel("Dune", mine: copy(status: "did_not_finish")).second, .text("You put it down"))
        XCTAssertEqual(ClubShelf.clubReadLabel("Dune", mine: nil).second, .text("Get a copy"))
        XCTAssertEqual(ClubShelf.clubReadLabel("Dune", mine: copy(status: "want_to_read")).second, .text("Get a copy"))
        XCTAssertEqual(ClubShelf.clubReadLabel("Dune", mine: nil, files: audio), ShelfLabel(title: "Dune", second: .text("Listen")))
    }

    func testFreeBookLabel() {
        XCTAssertEqual(ClubShelf.freeBookLabel("Emma", mine: copy(percent: 8), readers: ["Ana Ruiz"], editions: both).second, .progress(8))
        XCTAssertEqual(ClubShelf.freeBookLabel("Emma", mine: nil, readers: ["Priya Shah"], editions: both).second, .text("Priya is reading"))
        XCTAssertEqual(ClubShelf.freeBookLabel("Emma", mine: nil, readers: ["Priya Shah", "Leo", "Ana"], editions: both).second, .text("3 reading it"))
        XCTAssertEqual(ClubShelf.freeBookLabel("Emma", mine: nil, readers: [], editions: both).second, .text("Read or listen"))
    }

    func testPlacesFurthestFirst() {
        let copies = [
            copy(leo, percent: 12.6),
            copy(ana, status: "finished", percent: 100),
            copy(priya, percent: 99.9),
            copy(maya, status: "want_to_read", percent: 0),
            copy(leo, book: other, percent: 80),
        ]
        let places = ClubShelf.places(in: book, copies)
        XCTAssertEqual(places.map(\.userId), [ana, priya, leo])
        XCTAssertEqual(places.map(ClubShelf.placeText), ["Finished", "99%", "12%"])
    }

    func testYourPlace() {
        XCTAssertEqual(ClubShelf.yourPlaceText(copy()), "You're at 42%")
        XCTAssertEqual(ClubShelf.yourPlaceText(copy(status: "finished")), "You finished it")
        XCTAssertNil(ClubShelf.yourPlaceText(copy(status: "want_to_read")))
        XCTAssertNil(ClubShelf.yourPlaceText(nil))
    }

    /// What /api/v1/books/free sends.
    func testReadsAFreeBook() throws {
        let json = """
        [{"bookId":null,"title":"Emma","authors":["Jane Austen"],"coverUrl":null,"publishedYear":1815,"ebook":true,"audiobook":true,"onShelf":false,
          "candidate":{"title":"Emma","subtitle":null,"authors":["Jane Austen"],"coverUrl":null,"publishedYear":1815,"pageCount":null,"isbn13":null,"openLibraryId":"OL66513W","googleBooksId":null}},
         {"bookId":"\(book.uuidString.lowercased())","title":"Dracula","authors":["Bram Stoker"],"coverUrl":null,"publishedYear":null,"ebook":false,"audiobook":true,"onShelf":true,"candidate":null}]
        """
        let books = try JSONDecoder().decode([FreeBook].self, from: Data(json.utf8))
        XCTAssertEqual(books.map(\.editions), [both, audio])
        XCTAssertEqual(books[0].candidate?.openLibraryId, "OL66513W")
        XCTAssertEqual(books[1].bookId, book)
        XCTAssertEqual(Set(books.map(\.id)).count, 2)
    }
}
