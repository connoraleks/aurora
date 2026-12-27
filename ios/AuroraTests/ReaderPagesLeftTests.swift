import XCTest
@testable import Aurora

final class ReaderPagesLeftTests: XCTestCase {
    func testEveryTurnTakesOnePageOff() {
        XCTAssertEqual((0 ..< 4).map { ReaderPagesLeft.inChapter(lastShown: $0, pageCount: 4) }, [3, 2, 1, 0])
    }

    /// One file with several chapters, 100 letters to a page: count to the end of this
    /// chapter, not of the file.
    func testAChapterEndsWhereTheNextOneStarts() {
        func left(_ shown: Int, next: Int?) -> Int {
            ReaderPagesLeft.inChapter(lastShown: shown, pageCount: 10, nextChapterStart: next) { $0 / 100 }
        }
        // The next chapter opens page 4 (counted from 0): this one's last page is 3.
        XCTAssertEqual(left(1, next: 400), 2)
        XCTAssertEqual(left(3, next: 400), 0)
        // It starts halfway down page 4, which still has the end of this one.
        XCTAssertEqual(left(1, next: 450), 3)
        // It starts on the page showing.
        XCTAssertEqual(left(4, next: 450), 0)
        // The file's last chapter.
        XCTAssertEqual(left(6, next: nil), 3)
    }

    func testTheLine() {
        XCTAssertEqual(ReaderPagesLeft.line(chapterPages: 3, bookTime: 56 * 60), "3 pages left in chapter · 56 min left in book")
        XCTAssertEqual(ReaderPagesLeft.line(chapterPages: 1, bookTime: nil), "1 page left in chapter")
        XCTAssertEqual(ReaderPagesLeft.line(chapterPages: 0, bookTime: 60), "Last page in chapter · 1 min left in book")
        XCTAssertNil(ReaderPagesLeft.line(chapterPages: nil, bookTime: 0))
    }
}
