@testable import Aurora
import XCTest

/// A jump ahead in a comic used to save and share the new page at once, where a book waits to
/// see whether the reader stays (BrowsingGuard).
@MainActor
final class ComicPlaceTests: XCTestCase {
    /// Lands on the page it's asked for, as the comic's own pager does.
    private final class Pager: ComicPageJumping {
        weak var model: ComicReaderModel?
        func jump(toPage page: Int) { model?.showing(page: page) }
    }

    /// A 24-page comic open on page 6, with the library that remembers its place.
    @MainActor
    private final class OpenComic {
        let library = LibraryStore()
        let book: LocalBook
        let model: ComicReaderModel
        private let pager = Pager()

        init() {
            var book = LocalBook(id: UUID(), fileName: "", title: "Saga #12", authors: [], addedAt: Date())
            book.comic = LocalComic(pageCount: 24, page: 5, format: "zip")
            self.book = book
            library.add(book)
            model = ComicReaderModel(book: book, library: library, sessions: SessionLog(), api: nil)
            model.controller = pager
            pager.model = model
        }

        var savedPage: Int? { library.book(id: book.id)?.comic?.page }

        func close() { library.remove(book) }
    }

    func testTurningPagesSavesEachOne() {
        let comic = OpenComic()
        defer { comic.close() }
        let model = comic.model

        model.showing(page: 6)
        XCTAssertEqual(comic.savedPage, 6)
        model.showing(page: 5)
        XCTAssertEqual(comic.savedPage, 5)
    }

    func testAPeekAheadLeavesThePlaceAlone() {
        let comic = OpenComic()
        defer { comic.close() }
        let model = comic.model

        model.jump(toPage: 20)
        XCTAssertEqual(model.page, 20)
        XCTAssertEqual(comic.savedPage, 5)
        XCTAssertEqual(model.jumpBack.title, "Back to page 6")

        model.goBack()
        XCTAssertEqual(model.page, 5)
        model.showing(page: 6)
        XCTAssertEqual(comic.savedPage, 6)
    }

    func testAPageTakenFromAnotherDeviceIsThePlace() {
        let comic = OpenComic()
        defer { comic.close() }
        let model = comic.model

        model.offer(ReadingPlace(page: 20, percent: 87, readAt: Date()), unopened: comic.book)
        XCTAssertEqual(model.placeOffer.offerTitle, "Go to page 21")
        model.takePlaceOffer()
        XCTAssertNil(model.placeOffer.offerTitle)
        XCTAssertEqual(model.page, 20)
        XCTAssertEqual(comic.savedPage, 20)
        XCTAssertEqual(model.jumpBack.title, "Back to page 6")
        // Reading on from there, not peeking.
        model.showing(page: 21)
        XCTAssertEqual(comic.savedPage, 21)
    }

    func testThreePagesOnTheReaderIsReadingThere() {
        let comic = OpenComic()
        defer { comic.close() }
        let model = comic.model

        model.jump(toPage: 15)
        model.showing(page: 16)
        model.showing(page: 17)
        XCTAssertEqual(comic.savedPage, 5)
        model.showing(page: 18)
        XCTAssertEqual(comic.savedPage, 18)
        XCTAssertNil(model.jumpBack.title)
    }

    func testSettingThePlaceMovesItAtOnceAndUndoPutsItBack() {
        let comic = OpenComic()
        defer { comic.close() }
        let model = comic.model

        model.jump(toPage: 22)
        model.setPlaceHere()
        XCTAssertEqual(comic.savedPage, 22)
        XCTAssertNil(model.jumpBack.title)
        XCTAssertEqual(model.placeUndo.undoTitle, "Undo, back to page 6")

        model.undoSetPlace()
        XCTAssertEqual(model.page, 5)
        XCTAssertEqual(comic.savedPage, 5)
        XCTAssertNil(model.placeUndo.undoTitle)
        XCTAssertNil(model.jumpBack.title)
    }
}
