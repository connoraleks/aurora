import XCTest
@testable import Aurora

/// Your books in "Add books" on an open shelf (mirrors src/domain/add-to-shelf.test.ts).
final class AddToShelfTests: XCTestCase {
    private func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }

    private func own(_ n: Int, _ title: String) -> ShelfEntry {
        let book = ShelfEntry.Book(
            id: id(1000 + n), title: title, authors: ["Ann Vale"], coverUrl: nil, isbn13: nil,
            seriesName: nil, seriesPosition: nil, seriesCount: nil, pageCount: 300, publishedYear: nil
        )
        return ShelfEntry(
            id: id(n), bookId: book.id, status: "want_to_read", format: nil, progressPercent: 0, totalPages: nil, totalSeconds: nil, rating: nil,
            review: nil, reviewHasSpoilers: false, moods: [], pace: nil, finishedOn: nil, startedOn: nil, spoilerShield: false,
            updatedAt: "2026-01-01T00:00:00Z", book: book, seriesName: nil
        )
    }

    private var library: [ShelfEntry] { [own(1, "The Lantern Keeper"), own(2, "Salt Hours"), own(3, "Hollow Pines"), own(4, "Lantern Street")] }

    private func picks(_ query: String, fromCatalog: Set<UUID> = []) -> [UUID] {
        AddToShelf.picks(query, in: library, opened: [id(1)], fromCatalog: fromCatalog).map(\.id)
    }

    func testBeforeTypingShowsTheBooksThatWerentOnTheShelf() {
        XCTAssertEqual(picks(""), [id(2), id(3), id(4)])
        XCTAssertEqual(picks(" s"), [id(2), id(3), id(4)])
    }

    func testTypingFindsBooksAlreadyOnTheShelfToo() {
        XCTAssertEqual(picks("lantern"), [id(1), id(4)])
    }

    func testABookJustAddedFromTheResultsKeepsItsRowThere() {
        XCTAssertEqual(AddToShelf.picks("", in: library, opened: [], fromCatalog: [id(2)]).map(\.id), [id(1), id(3), id(4)])
        XCTAssertEqual(picks("salt", fromCatalog: [id(2)]), [])
    }

    func testABigLibraryShowsItsFirstBooks() {
        let many = (0 ..< 80).map { own(10 + $0, "Book \($0)") }
        XCTAssertEqual(AddToShelf.picks("", in: many, opened: [], fromCatalog: []).count, AddToShelf.shown)
        XCTAssertEqual(AddToShelf.shown, 30)
    }
}
