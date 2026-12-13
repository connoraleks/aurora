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

final class ComicRunTests: XCTestCase {
    private func issue(_ series: String, _ number: String?, volume: Int? = nil, percent: Double = 0, opened: TimeInterval? = nil) -> LocalBook {
        var book = LocalBook(id: UUID(), fileName: "x.cbz", title: "\(series) \(number ?? "")", authors: [], addedAt: Date(timeIntervalSince1970: 0))
        book.percent = percent
        book.lastOpenedAt = opened.map(Date.init(timeIntervalSince1970:))
        book.comic = LocalComic(pageCount: 24, format: "zip", series: series, number: number, volume: volume)
        return book
    }

    func testNextIssueInTheSeries() {
        let saga12 = issue("Saga", "12")
        let saga13 = issue("Saga", "13")
        let saga15 = issue("Saga", "15")
        let sagaVol2 = issue("Saga", nil, volume: 2)
        let other = issue("Monstress", "13")
        let books = [saga15, other, sagaVol2, saga13, saga12]
        XCTAssertEqual(ComicRun.next(after: saga12, in: books)?.id, saga13.id)
        // A gap in the run: the nearest later issue.
        XCTAssertEqual(ComicRun.next(after: saga13, in: books)?.id, saga15.id)
        XCTAssertNil(ComicRun.next(after: saga15, in: books))
        // Collected volumes are their own run.
        XCTAssertNil(ComicRun.next(after: sagaVol2, in: books))
        XCTAssertEqual(ComicRun.next(after: issue("Saga", nil, volume: 1), in: books)?.id, sagaVol2.id)
    }

    func testSeriesNamesMatchLoosely() {
        let first = issue("Spider-Man", "1")
        let second = issue("spider man", "2")
        let half = issue("Spider-Man", "1.5")
        XCTAssertEqual(ComicRun.next(after: first, in: [first, second])?.id, second.id)
        XCTAssertEqual(ComicRun.next(after: first, in: [first, second, half])?.id, half.id)
        // No series or number: nothing follows it.
        var loose = issue("Watchmen", nil)
        XCTAssertNil(ComicRun.next(after: loose, in: [loose, first]))
        loose.comic = nil
        XCTAssertNil(ComicRun.next(after: loose, in: [loose, first]))
    }

    func testUpNextFollowsTheLatestFinishedIssue() {
        let saga1 = issue("Saga", "1", percent: 100, opened: 100)
        let saga2 = issue("Saga", "2", percent: 100, opened: 200)
        let saga3 = issue("Saga", "3", percent: 30)
        let saga4 = issue("Saga", "4")
        let akira1 = issue("Akira", nil, volume: 1, percent: 100, opened: 300)
        let akira2 = issue("Akira", nil, volume: 2)
        // Finished to the end of what's here: nothing up next.
        let done1 = issue("Paper Girls", "1", percent: 100, opened: 400)
        // Not started: nothing up next either.
        let fresh1 = issue("Monstress", "1")
        let fresh2 = issue("Monstress", "2")
        let books = [saga4, saga3, saga2, saga1, akira2, akira1, done1, fresh1, fresh2]
        XCTAssertEqual(ComicRun.upNext(in: books).map(\.id), [akira2.id, saga3.id])
    }
}

final class FolderScanTests: XCTestCase {
    func testReadsICloudPlaceholderNames() {
        XCTAssertEqual(FolderScan.realName(".Saga 012 (2013).cbz.icloud"), "Saga 012 (2013).cbz")
        XCTAssertEqual(FolderScan.realName("Saga 012.cbz"), "Saga 012.cbz")
        XCTAssertTrue(FolderScan.isPlaceholder(".Dune.epub.icloud"))
        XCTAssertFalse(FolderScan.isPlaceholder("Dune.epub"))
    }

    func testPicksOutBooks() {
        XCTAssertTrue(FolderScan.isBook("Saga 012.CBZ"))
        XCTAssertTrue(FolderScan.isBook("Akira v1.cbr"))
        XCTAssertTrue(FolderScan.isBook("Dune.epub"))
        XCTAssertTrue(FolderScan.isBook("scan.pdf"))
        XCTAssertTrue(FolderScan.isBook(".Saga 013.cbz.icloud"))
        XCTAssertFalse(FolderScan.isBook("._Saga 012.cbz"))
        XCTAssertFalse(FolderScan.isBook(".DS_Store"))
        XCTAssertFalse(FolderScan.isBook("notes.txt"))
        XCTAssertFalse(FolderScan.isBook("cover.jpg"))
    }

    func testListsAFolderInReadingOrder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("folder-scan-\(UUID().uuidString)")
        let saga = root.appendingPathComponent("Saga")
        try FileManager.default.createDirectory(at: saga, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["Saga/Saga 010.cbz", "Saga/Saga 002.cbz", "Dune.epub", "notes.txt", "Saga/.Saga 011.cbz.icloud", "Saga/._Saga 002.cbz"] {
            try Data("x".utf8).write(to: root.appendingPathComponent(name))
        }
        let id = UUID()
        let files = FolderScan.files(in: root, folderId: id)
        XCTAssertEqual(files.map(\.relativePath), ["Dune.epub", "Saga/Saga 002.cbz", "Saga/Saga 010.cbz", "Saga/Saga 011.cbz"])
        XCTAssertEqual(files.map(\.isDownloaded), [true, true, true, false])
        XCTAssertEqual(files[1].title, "Saga #2")
        XCTAssertEqual(files[0].title, "Dune")
        XCTAssertEqual(files[1].id, "\(id.uuidString)/Saga/Saga 002.cbz")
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
