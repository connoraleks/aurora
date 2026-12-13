@testable import Aurora
import XCTest

final class ComicReaderTests: XCTestCase {
    func testBooksSavedBeforeComicsStillLoad() throws {
        let json = """
        [{"id":"7B1F6B0E-8E64-4C4A-9C55-0E1B9B6E0F11","fileName":"a.epub","title":"Dune","authors":["Frank Herbert"],
          "addedAt":"2026-12-01T10:00:00Z","percent":12}]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let books = try decoder.decode([LocalBook].self, from: Data(json.utf8))
        XCTAssertEqual(books.first?.title, "Dune")
        XCTAssertFalse(books[0].isComic)
    }

    func testComicKindFromTheFile() {
        XCTAssertEqual(LocalComic(pageCount: 24, format: "zip", series: "Saga", number: "12").suggestedKind, .issue)
        XCTAssertEqual(LocalComic(pageCount: 160, format: "zip", series: "Saga").suggestedKind, .collected)
        XCTAssertEqual(LocalComic(pageCount: 200, rightToLeft: true, format: "zip").suggestedKind, .manga)
        XCTAssertNil(LocalComic(pageCount: 30, format: "pdf").suggestedKind)
    }

    @MainActor
    func testComicFilesGoToTheComicReader() {
        XCTAssertTrue(BookImporter.isComic(URL(fileURLWithPath: "/tmp/Saga 012.cbz")))
        XCTAssertTrue(BookImporter.isComic(URL(fileURLWithPath: "/tmp/Akira v1.CBR")))
        XCTAssertTrue(BookImporter.isComic(URL(fileURLWithPath: "/tmp/scan.pdf")))
        XCTAssertFalse(BookImporter.isComic(URL(fileURLWithPath: "/tmp/dune.epub")))
    }
}
