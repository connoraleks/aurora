import ReaderKit
import XCTest
@testable import Aurora

final class JumpBackTests: XCTestCase {
    private let home = JumpBack.Place(position: Position(index: 3, offset: 120), label: "page 212")

    func testOffersThePlaceBeforeAJump() {
        var back = JumpBack()
        XCTAssertNil(back.title)
        back.willJump(from: home)
        XCTAssertEqual(back.title, "Back to page 212")
        XCTAssertEqual(back.place?.position, Position(index: 3, offset: 120))
    }

    func testForgetsAfterThreePageTurns() {
        var back = JumpBack()
        back.willJump(from: home)
        back.didTurnPage()
        back.didTurnPage()
        XCTAssertNotNil(back.place)
        back.didTurnPage()
        XCTAssertNil(back.place)
    }

    func testANewJumpRestartsTheCount() {
        var back = JumpBack()
        back.willJump(from: home)
        back.didTurnPage()
        back.didTurnPage()
        let there = JumpBack.Place(position: Position(index: 9, offset: 0), label: "page 400")
        back.willJump(from: there)
        back.didTurnPage()
        back.didTurnPage()
        XCTAssertEqual(back.title, "Back to page 400")
    }

    func testClear() {
        var back = JumpBack()
        back.willJump(from: home)
        back.clear()
        XCTAssertNil(back.title)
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
