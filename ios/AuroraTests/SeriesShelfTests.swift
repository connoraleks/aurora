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
    var named: TitleSeries?
    var bookcaseGenre: String?

    var bookcaseSeries: SeriesSource {
        SeriesSource(ownName: ownName, ownPosition: ownPosition, named: named, title: bookcaseTitle,
                     catalogName: catalogName, catalogPosition: catalogPosition, catalogCount: catalogCount)
    }
}

final class SeriesShelfTests: XCTestCase {
    /// A series' spines match, so its books share the genre most of them have.
    func testSeriesGenres() {
        func book(_ genre: String?, _ series: String?) -> Book { Book(bookcaseTitle: "A Standalone", catalogName: series, bookcaseGenre: genre) }
        XCTAssertEqual(SeriesShelf.seriesGenres([book("fantasy", "The Dark Tower"), book("horror", "The Dark Tower"), book("horror", "Dark Tower Series")]), ["darktower": "horror"])
        XCTAssertEqual(SeriesShelf.seriesGenres([book("thriller", "Pair"), book("fantasy", "Pair")]), ["pair": "fantasy"])
        XCTAssertEqual(SeriesShelf.seriesGenres([book("fantasy", nil), book(nil, "Unknown")]), [:])
    }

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

    func testEditWritesOnlyAChangedSeries() {
        func edit(_ book: Book, _ name: String, _ number: String = "") -> SeriesShelf.Edit {
            SeriesShelf.edit(book.bookcaseSeries, name: name, number: number)
        }
        let dune = Book(bookcaseTitle: "Dune Messiah", catalogName: "Dune", catalogPosition: 2, catalogCount: 6)
        XCTAssertEqual(edit(Book(bookcaseTitle: "Mistborn #2"), "Mistborn", "2"), .unchanged)
        XCTAssertEqual(edit(dune, " Dune ", "#2"), .unchanged)
        XCTAssertEqual(edit(Book(bookcaseTitle: "A Standalone"), ""), .unchanged)
        let fixed = Book(bookcaseTitle: "Dune Messiah", ownName: "Cosmere", ownPosition: 4, catalogName: "Dune", catalogPosition: 2)
        XCTAssertEqual(edit(fixed, "Dune", "2"), .save(name: nil, position: nil))
        XCTAssertEqual(edit(Book(bookcaseTitle: "A Standalone", ownName: "Cosmere"), ""), .save(name: nil, position: nil))
        XCTAssertEqual(edit(dune, ""), .save(name: "", position: nil))
        XCTAssertEqual(edit(dune, "Dune  Chronicles", "2,5"), .save(name: "Dune Chronicles", position: 2.5))
        XCTAssertEqual(edit(dune, "", "3"), .problem("Give the series a name, or clear its number too."))
        XCTAssertEqual(edit(dune, "Dune", "two"), .problem("The number should be like 1, 2 or 2.5."))
    }

    /// "The Three-Body Problem" next to its sequels: named after the series, so it's book 1.
    func testABookNamedAfterItsSeriesJoinsIt() {
        func liu(_ title: String, own: String? = nil, ownPosition: Double? = nil, catalog: String? = nil, catalogPosition: Double? = nil, author: String = "Cixin Liu") -> Book {
            Book(status: "finished", bookcaseTitle: title, bookcaseAuthors: [author], ownName: own, ownPosition: ownPosition,
                 catalogName: catalog, catalogPosition: catalogPosition)
        }
        let sequels = [liu("The Dark Forest (The Three-Body Problem Series, #2)"), liu("Death's End (The Three-Body Problem Series, #3)"),
                       liu("The Redemption of Time", own: "Three-Body Problem", ownPosition: 4, author: "Baoshu")]
        var first = liu("The Three-Body Problem")
        let found = SeriesShelf.titleSeries([first] + sequels)
        XCTAssertEqual(found[first.id], TitleSeries(name: "Three-Body Problem", position: 1))
        first.named = found[first.id]
        XCTAssertEqual(SeriesShelf.placement(first.bookcaseSeries)?.key, "threebodyproblem")
        let (series, standalone) = SeriesShelf.shelves([first] + sequels)
        XCTAssertTrue(standalone.isEmpty)
        XCTAssertEqual(series.count, 1)
        XCTAssertEqual(series[0].entries.map(\.bookcaseTitle).first, "The Three-Body Problem")
        XCTAssertEqual(series[0].summary, "4 of 4 read · Series finished")

        // Filed alone under another name by the catalog: still joins. With company there: stays.
        let filed = liu("The Three-Body Problem", catalog: "Remembrance of Earth's Past", catalogPosition: 1)
        XCTAssertEqual(SeriesShelf.titleSeries([filed] + sequels)[filed.id]?.position, 1)
        let company = liu("The Dark Forest", catalog: "Remembrance of Earth's Past", catalogPosition: 2)
        XCTAssertNil(SeriesShelf.titleSeries([filed, company] + sequels)[filed.id])

        // Books 1 and 4 under the series' own name, 2 and 3 under the first book's: one series.
        let past = "Remembrance of Earth's Past", own = "The Three-Body Problem"
        let book1 = liu(own, catalog: past, catalogPosition: 1, author: "Liu Cixin")
        let book2 = liu("The Dark Forest", catalog: own, catalogPosition: 2, author: "Liu Cixin")
        let book3 = liu("Death's End", catalog: own, catalogPosition: 3)
        let book4 = liu("The Redemption of Time", catalog: past, catalogPosition: 4, author: "Baoshu")
        var both = [book4, book3, book2, book1]
        let joined = SeriesShelf.titleSeries(both)
        for i in both.indices { both[i].named = joined[both[i].id] }
        let shelf = SeriesShelf.shelves(both, missing: ["remembranceofearthspast": [MissingSeriesBook(id: UUID(), title: "Five", coverUrl: nil, position: 5)]]).series
        XCTAssertEqual(shelf.count, 1)
        XCTAssertEqual(shelf[0].key, "threebodyproblem")
        XCTAssertEqual(Set(shelf[0].keys), ["remembranceofearthspast", "threebodyproblem"])
        XCTAssertEqual(shelf[0].entries.map(\.id), [book1.id, book2.id, book3.id, book4.id])
        XCTAssertEqual(shelf[0].summary, "4 of 5 read · Next up: #5 Five")
        // Not when a book there has no number.
        XCTAssertTrue(SeriesShelf.titleSeries([book1, book2, book3, liu("The Redemption of Time", catalog: past, author: "Baoshu")]).isEmpty)

        // The reader's own fix, another author's book, and a series with no other book stay as they are.
        XCTAssertTrue(SeriesShelf.titleSeries([liu("The Three-Body Problem", own: "")] + sequels).isEmpty)
        XCTAssertTrue(SeriesShelf.titleSeries([liu("The Three-Body Problem", author: "Someone Else")] + sequels).isEmpty)
        XCTAssertTrue(SeriesShelf.titleSeries([liu("The Three-Body Problem")]).isEmpty)

        // A series that already has a book 1 takes it unnumbered.
        let dune = liu("Dune", author: "Frank Herbert")
        let one = liu("Dune: The Graphic Novel (Dune, #1)", author: "Frank Herbert")
        XCTAssertEqual(SeriesShelf.titleSeries([one, dune])[dune.id], TitleSeries(name: "Dune", position: nil))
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
