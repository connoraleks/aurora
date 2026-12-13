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

    func testComicsSavedBeforeVerticalScrollStillLoad() throws {
        let json = """
        [{"id":"7B1F6B0E-8E64-4C4A-9C55-0E1B9B6E0F12","fileName":"a.cbz","title":"Saga #12","authors":[],
          "addedAt":"2026-12-12T10:00:00Z","percent":40,
          "comic":{"pageCount":24,"page":9,"rightToLeft":false,"format":"zip","series":"Saga","number":"12"}}]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let books = try decoder.decode([LocalBook].self, from: Data(json.utf8))
        XCTAssertEqual(books[0].comic?.page, 9)
        // Not chosen yet: the reader decides from the pages' shape.
        XCTAssertNil(books[0].comic?.vertical)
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

final class ComicNameTests: XCTestCase {
    func testCleansScannerFileNames() {
        let name = ComicName(parsing: "Absolute Martian Manhunter v02 - The Agency (2026) (digital) (Son of Ultron-Empire).cbz")
        XCTAssertEqual(name, ComicName(series: "Absolute Martian Manhunter", volume: 2, subtitle: "The Agency", year: 2026))
        XCTAssertEqual(name.title, "Absolute Martian Manhunter Vol. 2: The Agency")
        XCTAssertEqual(name.searchQuery, "Absolute Martian Manhunter 2")
        XCTAssertEqual(ComicName(parsing: "Batman_125_(2022)_[digital].cbr").title, "Batman #125")
        XCTAssertEqual(ComicName(parsing: "Saga v01 003 (2012).cbz").title, "Saga #3")
        XCTAssertEqual(ComicName(parsing: "Saga 012 (2013) (Digital) (Zone-Empire)").title, "Saga #12")
        XCTAssertEqual(ComicName(parsing: "Watchmen (1987).pdf").title, "Watchmen")
        XCTAssertEqual(ComicName(parsing: "Akira Volume 1").title, "Akira Vol. 1")
        XCTAssertEqual(ComicName(parsing: "1984").title, "1984")
        XCTAssertTrue(ComicName.looksRaw("Saga 012 (2013) (Digital)"))
        XCTAssertFalse(ComicName.looksRaw("Saga #12"))
    }
}
