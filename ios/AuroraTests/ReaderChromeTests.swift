import ReaderKit
import XCTest
@testable import Aurora

final class JumpBackTests: XCTestCase {
    private let home = JumpBack<Position>.Place(position: Position(index: 3, offset: 120), label: "page 212")

    func testOffersThePlaceBeforeAJump() {
        var back = JumpBack<Position>()
        XCTAssertNil(back.title)
        back.willJump(from: home)
        XCTAssertEqual(back.title, "Back to page 212")
        XCTAssertEqual(back.place?.position, Position(index: 3, offset: 120))
    }

    func testForgetsAfterThreePageTurns() {
        var back = JumpBack<Position>()
        back.willJump(from: home)
        back.didTurnPage()
        back.didTurnPage()
        XCTAssertNotNil(back.place)
        back.didTurnPage()
        XCTAssertNil(back.place)
    }

    func testANewJumpRestartsTheCount() {
        var back = JumpBack<Position>()
        back.willJump(from: home)
        back.didTurnPage()
        back.didTurnPage()
        let there = JumpBack<Position>.Place(position: Position(index: 9, offset: 0), label: "page 400")
        back.willJump(from: there)
        back.didTurnPage()
        back.didTurnPage()
        XCTAssertEqual(back.title, "Back to page 400")
    }

    func testMovingThePlaceOffersTheOldOne() {
        let old = JumpBack<Position>.Place(position: Position(index: 12, offset: 40), label: "14%")
        var undo = JumpBack<Position>()
        undo.placeMoved(from: old, percent: 14.77, to: 0.18)
        XCTAssertEqual(undo.undoTitle, "Undo, back to 14%")
        XCTAssertEqual(undo.place?.position, Position(index: 12, offset: 40))

        // Set again on the same page: nothing worth taking back.
        undo.placeMoved(from: home, percent: 0.18, to: 0.3)
        XCTAssertNil(undo.undoTitle)
    }

    func testClear() {
        var back = JumpBack<Position>()
        back.willJump(from: home)
        back.clear()
        XCTAssertNil(back.title)
    }
}

@MainActor
final class SetPlaceTests: XCTestCase {
    /// One stray tap on "Set my place here" at the start of a book lost the reader's place.
    func testUndoPutsThePlaceBack() async throws {
        let library = LibraryStore()
        ShowcaseBook.install(in: library, entryId: ShowcaseFixtures.eLantern, bookId: ShowcaseFixtures.lantern, percent: 0)
        defer { ShowcaseBook.unlink(in: library, keeping: false) }
        let book = try XCTUnwrap(library.books.first { $0.title == ShowcaseFixtures.lanternTitle })
        let model = ReaderModel(book: book, library: library, sessions: SessionLog(), api: nil)
        await model.load()
        guard case let .ready(session) = model.loadState else { return XCTFail("the book didn't open") }
        await session.prepare()
        let place = try XCTUnwrap(model.position(atPercent: 60))
        func saved() -> LocalBook? { library.book(id: book.id) }
        func page() -> Position? { saved()?.lastLocatorJSON.flatMap { PositionCodec.decode($0, in: session.document) } }

        // Saved places also name their file, so both sides go through the codec.
        let read = try XCTUnwrap(PositionCodec.decode(PositionCodec.encode(place), in: session.document))

        // Reading at 60%, then a peek at the first page: the place stays.
        model.positionChanged(place, info: info(place))
        let percent = try XCTUnwrap(saved()?.percent)
        XCTAssertEqual(page(), read)
        XCTAssertEqual(percent, 60, accuracy: 1)
        let start = Position(index: 0, offset: 0)
        model.positionChanged(start, info: info(start, isJump: true))
        XCTAssertEqual(saved()?.percent, percent)
        XCTAssertNil(model.placeUndo.undoTitle)

        model.setPlaceHere()
        XCTAssertEqual(try XCTUnwrap(saved()?.percent), 0, accuracy: 1)
        XCTAssertEqual(model.placeUndo.undoTitle, "Undo, back to \(Percent.text(percent))")

        model.undoSetPlace()
        XCTAssertEqual(saved()?.percent, percent)
        XCTAssertEqual(page(), read)
        XCTAssertNil(model.placeUndo.undoTitle)
        XCTAssertNil(model.jumpBack.title)
    }

    /// The account's answer came after the book had opened and a page had been turned.
    func testAnOfferedPlaceIsTakenAndSent() async throws {
        let library = LibraryStore()
        ShowcaseBook.install(in: library, entryId: ShowcaseFixtures.eLantern, bookId: ShowcaseFixtures.lantern, percent: 0)
        defer { ShowcaseBook.unlink(in: library, keeping: false) }
        let book = try XCTUnwrap(library.books.first { $0.title == ShowcaseFixtures.lanternTitle })
        let model = ReaderModel(book: book, library: library, sessions: SessionLog(), api: nil)
        await model.load()
        guard case let .ready(session) = model.loadState else { return XCTFail("the book didn't open") }
        await session.prepare()
        let start = Position(index: 0, offset: 0)
        model.positionChanged(start, info: info(start))
        let turned = Position(index: 0, offset: 40)
        model.positionChanged(turned, info: info(turned))
        let read = try XCTUnwrap(library.book(id: book.id)?.placeChangedAt)

        var unopened = book
        unopened.placeChangedAt = nil
        let there = try XCTUnwrap(model.position(atPercent: 60))
        let place = ReadingPlace(chapterIndex: there.index, offset: there.offset, percent: 60, readAt: read.addingTimeInterval(-3600))
        model.offer(place, unopened: unopened)
        XCTAssertEqual(model.placeOffer.offerTitle, "Go to 60%")

        await model.takePlaceOffer()
        XCTAssertNil(model.placeOffer.offerTitle)
        let after = try XCTUnwrap(library.book(id: book.id))
        XCTAssertEqual(after.percent, 60)
        XCTAssertGreaterThan(try XCTUnwrap(after.placeChangedAt), read, "Later than the page turned here, so it wins on every device.")
        XCTAssertEqual(PlaceRules.unsent(in: [after]).count, 1)
    }

    private func info(_ position: Position, isJump: Bool = false) -> PageInfo {
        PageInfo(pageInChapter: 0, chapterPageCount: 1, isEstimate: false, isJump: isJump, chapter: position.index)
    }
}

final class ContentsProgressTests: XCTestCase {
    func testFractionsRunToTheNextEntry() {
        let fractions = ContentsProgress.fractions(starts: [0, 100, 300], total: 400, current: 200)
        XCTAssertEqual(fractions, [1, 0.5, 0])
    }

    func testEntriesSharingAStartUseTheNextLaterOne() {
        // A part heading and its first chapter start at the same place.
        let fractions = ContentsProgress.fractions(starts: [0, 0, 100], total: 200, current: 50)
        XCTAssertEqual(fractions, [0.5, 0.5, 0])
    }

    func testCurrentEntryIsTheLastAtOrBefore() {
        XCTAssertEqual(ContentsProgress.currentEntry(starts: [0, 100, 300], current: 299), 1)
        XCTAssertEqual(ContentsProgress.currentEntry(starts: [0, 100, 300], current: 300), 2)
        XCTAssertEqual(ContentsProgress.currentEntry(starts: [0, 0, 100], current: 10), 1)
        XCTAssertNil(ContentsProgress.currentEntry(starts: [50, 100], current: 10))
    }
}

@MainActor
final class AnnotationStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func bookmark(_ chapter: Int, _ offset: Int) -> Annotation {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return Annotation(
            id: UUID(), kind: .bookmark, position: Position(index: chapter, offset: offset), length: 0,
            colour: nil, excerpt: "It was a dark", note: nil, chapterTitle: "One", createdAt: now, updatedAt: now
        )
    }

    func testBookmarksPersistPerBook() {
        let store = AnnotationStore(bookKey: "urn:uuid:book-a", directory: directory)
        store.add(bookmark(2, 40))
        store.add(bookmark(1, 10))

        let reopened = AnnotationStore(bookKey: "urn:uuid:book-a", directory: directory)
        XCTAssertEqual(reopened.bookmarks.map(\.position.index), [1, 2])
        XCTAssertTrue(AnnotationStore(bookKey: "urn:uuid:book-b", directory: directory).bookmarks.isEmpty)
    }

    func testBookmarksOnTheVisibleText() {
        let store = AnnotationStore(bookKey: "k", directory: directory)
        let mark = bookmark(2, 40)
        store.add(mark)
        XCTAssertEqual(store.bookmarks(inChapter: 2, text: 0 ..< 100).map(\.id), [mark.id])
        XCTAssertTrue(store.bookmarks(inChapter: 2, text: 41 ..< 100).isEmpty)
        XCTAssertTrue(store.bookmarks(inChapter: 3, text: 0 ..< 100).isEmpty)
        XCTAssertTrue(store.bookmarks(inChapter: 2, text: 40 ..< 40).isEmpty)

        store.remove(ids: [mark.id])
        XCTAssertTrue(AnnotationStore(bookKey: "k", directory: directory).bookmarks.isEmpty)
    }
}
