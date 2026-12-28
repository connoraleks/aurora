import XCTest
@testable import Aurora

/// The Cover widget's chapter line, worked out from the book's percent.
final class CoverWidgetTests: XCTestCase {
    private func book(percent: Double, format: String = "physical", pages: Int? = 400, seconds: Int? = nil,
                      chapters: [WidgetSnapshot.ChapterMark]? = nil, series: String? = nil, authors: [String] = ["A. Writer"]) -> WidgetSnapshot.Book {
        .init(id: UUID(), bookId: UUID(), title: "Book", authors: authors, percent: percent, remaining: nil, finishText: nil, coverFile: nil,
              format: format, totalPages: pages, totalSeconds: seconds, series: series, chapters: chapters)
    }

    private let marks: [WidgetSnapshot.ChapterMark] = [
        .init(title: "Prologue", start: 0, end: 10),
        .init(title: "7", start: 10, end: 30),
        .init(title: "The Glass Road", start: 30, end: 40, audioStart: 3000, audioEnd: 4200),
    ]

    func testChapterLineForPaperCountsPagesLeft() {
        let b = book(percent: 35, chapters: marks)
        XCTAssertEqual(b.chapterTitle, "The Glass Road")
        // 5% of 400 pages.
        XCTAssertEqual(b.chapterLeft, "20 pages left in chapter")
        XCTAssertEqual(b.placeLine, "The Glass Road · 20 pages left in chapter")
    }

    func testBareNumberGetsTheWordChapter() {
        XCTAssertEqual(book(percent: 12, chapters: marks).chapterTitle, "Chapter 7")
    }

    func testAudiobookUsesTheChapterTimes() {
        // Halfway through a 20-minute chapter.
        let b = book(percent: 35, format: "audiobook", pages: nil, seconds: 10000, chapters: marks)
        XCTAssertEqual(b.chapterLeft, "10 min left in chapter")
    }

    func testAudiobookWithoutChapterTimesUsesItsLength() {
        let b = book(percent: 15, format: "audiobook", pages: nil, seconds: 36000, chapters: marks)
        // 15% left of the chapter's 10–30% = 15% of 10 hours.
        XCTAssertEqual(b.chapterLeft, "1 hr 30 min left in chapter")
    }

    func testNoChaptersFallsBackToThePage() {
        XCTAssertEqual(book(percent: 41, pages: 380).placeLine, "Page 156 of 380")
        XCTAssertNil(book(percent: 41, pages: nil).placeLine)
    }

    func testNoLengthLeavesOutTimeLeft() {
        let b = book(percent: 35, pages: nil, chapters: marks)
        XCTAssertNil(b.chapterLeft)
        XCTAssertEqual(b.placeLine, "The Glass Road")
    }

    func testOverlinePrefersTheSeries() {
        XCTAssertEqual(book(percent: 1, series: "Book 2 · The Ashfall Cycle").overline, "Book 2 · The Ashfall Cycle")
        XCTAssertEqual(book(percent: 1).overline, "A. Writer")
        XCTAssertNil(book(percent: 1, authors: []).overline)
    }

    func testPercentLeftIsNotRepeated() {
        var b = book(percent: 72.5)
        b.remaining = "28% to go"
        XCTAssertNil(b.leftInBook)
        b.remaining = "4h 10m left"
        XCTAssertEqual(b.leftInBook, "4h 10m left")
    }

    func testSeriesLine() {
        XCTAssertEqual(WidgetSnapshot.Book.seriesLine(name: "Mistborn", position: 2), "Book 2 · Mistborn")
        XCTAssertEqual(WidgetSnapshot.Book.seriesLine(name: "Mistborn", position: 2.5), "Book 2.5 · Mistborn")
        XCTAssertEqual(WidgetSnapshot.Book.seriesLine(name: "Mistborn", position: nil), "Mistborn")
    }

    func testOldSnapshotsStillDecode() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","bookId":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"T","authors":[],"percent":5}"#
        let b = try JSONDecoder().decode(WidgetSnapshot.Book.self, from: Data(json.utf8))
        XCTAssertNil(b.chapters)
        XCTAssertNil(b.series)
    }

    func testDayLetters() {
        XCTAssertEqual(WidgetSnapshot.dayLetter("2026-12-14"), "M")
        XCTAssertEqual(WidgetSnapshot.dayLetter("2026-12-13"), "S")
    }

    func testCoverPixelsMatchWhatTheTileDraws() {
        // The Duo's tall tile draws the art 544pt tall: 1632px at 3x.
        XCTAssertEqual(WidgetStore.coverPixels(filling: CGSize(width: 329, height: 544), scale: 3), 1632)
        // A small tile fills its width: 170pt wide art is 255pt tall, 765px at 3x.
        XCTAssertEqual(WidgetStore.coverPixels(filling: CGSize(width: 170, height: 170), scale: 3), 765)
        // A huge ask is capped at twice the tile's pixels.
        XCTAssertEqual(WidgetStore.coverPixels(filling: CGSize(width: 100, height: 1000), scale: 3), 1643)
    }

    func testWholeCoverPixelsMatchWhatItDraws() {
        // The Duo's tall tile: a book is as tall as the space, 334pt, so 1002px at 3x.
        XCTAssertEqual(WidgetStore.coverPixels(fitting: CGSize(width: 293, height: 334), scale: 3), 1002)
        // The large tile is much wider than tall: room for wide art, but no more than it can use.
        XCTAssertEqual(WidgetStore.coverPixels(fitting: CGSize(width: 293, height: 160), scale: 3), 720)
        XCTAssertEqual(WidgetStore.coverPixels(fitting: .zero, scale: 3), 300)
    }
}
