import XCTest
@testable import Aurora

/// Same cases as src/domain/series-shelf.test.ts, so both platforms group series alike.
private struct Book: BookcaseItem {
    let id = UUID()
    var status = "want_to_read"
    var rating: Int?
    var finishedOn: String?
    var updatedAt = "2026-12-01T00:00:00Z"
    var progressPercent: Double = 0
    let bookcaseTitle: String
    var bookcaseAuthors: [String] = ["A"]
    var bookcaseCoverURL: URL? { nil }
    let bookcaseBookId = UUID()
    var bookcaseIsComic: Bool { false }
    var ownName: String?
    var ownPosition: Double?
    var catalogName: String?
    var catalogPosition: Double?
    var catalogCount: Int?

    var bookcaseSeries: SeriesSource {
        SeriesSource(ownName: ownName, ownPosition: ownPosition, title: bookcaseTitle,
                     catalogName: catalogName, catalogPosition: catalogPosition, catalogCount: catalogCount)
    }
}

final class SeriesShelfTests: XCTestCase {
    func testPlacementPrefersFixThenCatalogThenTitle() {
        let catalog = SeriesShelf.placement(Book(bookcaseTitle: "Oathbringer", catalogName: "The Stormlight Archive", catalogPosition: 3, catalogCount: 5).bookcaseSeries)
        XCTAssertEqual(catalog?.name, "The Stormlight Archive")
        XCTAssertEqual(catalog?.position, 3)
        XCTAssertEqual(catalog?.count, 5)
        let guessed = SeriesShelf.placement(Book(bookcaseTitle: "Mistborn #2").bookcaseSeries)
        XCTAssertEqual(guessed?.name, "Mistborn")
        XCTAssertEqual(guessed?.position, 2)
        XCTAssertEqual(guessed?.confirmed, false)
        XCTAssertNil(SeriesShelf.placement(Book(bookcaseTitle: "Mistborn #2", ownName: "").bookcaseSeries))
        XCTAssertEqual(SeriesShelf.placement(Book(bookcaseTitle: "Some Book", ownName: "Cosmere", ownPosition: 4).bookcaseSeries)?.position, 4)
        XCTAssertNil(SeriesShelf.placement(Book(bookcaseTitle: "A Standalone").bookcaseSeries))
        XCTAssertEqual(SeriesShelf.placement(Book(bookcaseTitle: "Words of Radiance (The Stormlight Archive, #2)").bookcaseSeries)?.key, "stormlightarchive")
    }

    func testShelvesInReadingOrderWithNextUp() {
        func sa(_ t: String, _ p: Double, _ status: String = "want_to_read", _ pct: Double = 0) -> Book {
            Book(status: status, progressPercent: pct, bookcaseTitle: t, catalogName: "The Stormlight Archive", catalogPosition: p, catalogCount: 5)
        }
        let missing = [MissingSeriesBook(id: UUID(), title: "Rhythm of War", coverUrl: nil, position: 4),
                       MissingSeriesBook(id: UUID(), title: "The Way of Kings", coverUrl: nil, position: 1)]
        let (series, standalone) = SeriesShelf.shelves(
            [sa("Oathbringer", 3, "reading", 40), sa("The Way of Kings", 1, "finished"),
             Book(status: "finished", bookcaseTitle: "Words of Radiance (The Stormlight Archive, #2)"), Book(bookcaseTitle: "Dune")],
            missing: ["stormlightarchive": missing])
        XCTAssertEqual(series.count, 1)
        XCTAssertEqual(series[0].entries.map(\.bookcaseTitle), ["The Way of Kings", "Words of Radiance (The Stormlight Archive, #2)", "Oathbringer"])
        XCTAssertEqual(series[0].missing.map(\.title), ["Rhythm of War"])
        XCTAssertEqual(series[0].summary, "2 of 5 read · Reading Oathbringer (40%)")
        XCTAssertEqual(standalone.map(\.bookcaseTitle), ["Dune"])
    }

    func testSummaryNextUpAndFinished() {
        func m(_ t: String, _ p: Double, _ s: String) -> Book { Book(status: s, bookcaseTitle: t, catalogName: "Mistborn", catalogPosition: p, catalogCount: 3) }
        XCTAssertEqual(SeriesShelf.shelves([m("The Final Empire", 1, "finished"), m("The Well of Ascension", 2, "want_to_read")]).series[0].summary,
                       "1 of 3 read · Next up: #2 The Well of Ascension")
        XCTAssertEqual(SeriesShelf.shelves([m("The Final Empire", 1, "finished"), m("The Well of Ascension", 2, "finished"), m("The Hero of Ages", 3, "finished")]).series[0].summary,
                       "3 of 3 read · Series finished")
    }

    func testSectionsKeepBooksOutsideASeries() {
        let sections = Bookcase.sections([Book(bookcaseTitle: "Mistborn #1"), Book(bookcaseTitle: "Dune")], sort: .series)
        XCTAssertEqual(sections.map(\.title), ["Mistborn", "Not in a series"])
        XCTAssertEqual(sections[0].summary, "0 of 1 read · Next up: #1 Mistborn #1")
    }

    func testSeriesSortForCustomShelves() {
        let items = [Book(bookcaseTitle: "Zed"), Book(bookcaseTitle: "Mistborn #2"), Book(bookcaseTitle: "Mistborn #1"), Book(bookcaseTitle: "Apple")]
        XCTAssertEqual(Bookcase.sort(items, by: .series).map(\.bookcaseTitle), ["Mistborn #1", "Mistborn #2", "Apple", "Zed"])
    }
}
