import XCTest
@testable import Aurora

/// The same cases as src/domain/series-search.test.ts, for what the app works out itself.
final class SeriesSearchTests: XCTestCase {
    private func book(_ title: String, _ position: Double?, author: String = "Frank Herbert") -> BookCandidate {
        BookCandidate(title: title, subtitle: nil, authors: [author], coverUrl: "https://covers.example/\(title.count).jpg", publishedYear: 1965, pageCount: nil,
                      isbn13: nil, openLibraryId: "OL-\(title)", googleBooksId: nil, shelf: nil, bookId: nil, seriesName: "Dune", seriesPosition: position)
    }

    /// Your copy. `own` is the series you filed it in yourself, "" for none.
    private func copy(_ title: String, _ status: String, _ series: (name: String, position: Double)? = nil, author: String = "Frank Herbert", own: String? = nil) -> ShelfEntry {
        let book = ShelfEntry.Book(
            id: UUID(), title: title, authors: [author], coverUrl: nil, isbn13: nil,
            seriesName: series?.name, seriesPosition: series?.position, seriesCount: nil, pageCount: nil, publishedYear: nil
        )
        return ShelfEntry(
            id: UUID(), bookId: book.id, status: status, format: nil, progressPercent: 0, totalPages: nil, totalSeconds: nil, rating: nil,
            review: nil, reviewHasSpoilers: false, moods: [], pace: nil, finishedOn: nil, startedOn: nil, spoilerShield: false,
            updatedAt: "2026-12-01T00:00:00Z", book: book, seriesName: own
        )
    }

    private func summary(_ name: String, _ count: Int = 3, author: String? = "Frank Herbert") -> SeriesSummary {
        SeriesSummary(key: SeriesShelf.key(name), name: name, author: author, count: count, books: [])
    }

    private func match(_ name: String, _ count: Int = 3, author: String? = "Frank Herbert", inLibrary: Int = 0) -> SeriesMatch {
        SeriesMatch(series: summary(name, count, author: author), inLibrary: inLibrary)
    }

    private var found: [BookCandidate] { [book("Dune", 1), book("Dune Messiah", 2), book("Children of Dune", 3)] }

    // MARK: - Search

    func testTheExactNameIsFirstThenNamesThenAuthorsWithoutASeriesOfOne() {
        let list = [match("Legends of Dune"), match("Great Schools", author: "Dune Smith"), match("Dune"), match("Dune Alone", 1), match("Emma")]
        XCTAssertEqual(SeriesSearch.rank("dune", list).map(\.series.name), ["Dune", "Legends of Dune", "Great Schools"])
    }

    private var shelf: [ShelfEntry] {
        [copy("Dune Messiah", "want_to_read", ("Dune", 2)), copy("Dune", "finished", ("Dune", 1)), copy("Emma", "finished", author: "Jane Austen")]
    }

    func testFindsTheSeriesOfYourOwnBooks() {
        let mine = SeriesSearch.library("dun", in: shelf)
        XCTAssertEqual(mine.map(\.series.name), ["Dune"])
        XCTAssertEqual(mine.first?.series.author, "Frank Herbert")
        XCTAssertEqual(mine.first?.series.count, 2)
        XCTAssertEqual(mine.first?.inLibrary, 2)
        XCTAssertEqual(mine.first?.series.books.map(\.title), ["Dune", "Dune Messiah"])
        XCTAssertTrue(SeriesSearch.library("emma", in: shelf).isEmpty)
    }

    func testListsYoursFirstWithTheCatalogsCountAndEachSeriesOnce() {
        let merged = SeriesSearch.merge(SeriesSearch.library("dune", in: shelf), [summary("Legends of Dune"), summary("Dune", 6)], limit: 5)
        XCTAssertEqual(merged.map(\.series.name), ["Dune", "Legends of Dune"])
        XCTAssertEqual(merged.map(\.series.count), [6, 3])
        XCTAssertEqual(merged.map(\.inLibrary), [2, 0])
    }

    func testSaysWhoseSeriesItIsAndHowMuchOfItYouHave() {
        XCTAssertEqual(match("Dune", 6, inLibrary: 1).facts, "Frank Herbert · 6 books · 1 in your library")
        XCTAssertEqual(match("Dune", 2, author: nil).facts, "2 books")
    }

    // MARK: - The series' page

    func testShowsTheSeriesInOrderWithYoursMarkedAndWhatsMissing() {
        let space = SeriesSpace(name: "Dune", author: "Frank Herbert", shelf: [copy("Dune", "finished"), copy("Emma", "finished", author: "Jane Austen")], found: found)
        XCTAssertEqual(space.tiles.map(\.title), ["Dune", "Dune Messiah", "Children of Dune"])
        XCTAssertEqual(space.tiles.map(\.position), [1, 2, 3])
        XCTAssertEqual(space.tiles.map(\.status), ["finished", nil, nil])
        XCTAssertEqual(space.missing.map(\.title), ["Dune Messiah", "Children of Dune"])
        XCTAssertEqual(SeriesSpace.countLine(of: space.tiles.count, mine: space.mine), "3 books · 1 in your library")
        XCTAssertEqual(SeriesSpace.addRestLabel(mine: space.mine, missing: space.missing.count), "Add the other 2 books")
    }

    func testShowsYoursBeforeTheCatalogAnswersWithoutOneYouTookOutOfTheSeries() {
        let shelf = [copy("Dune", "finished", ("Dune", 1)), copy("Dune Messiah", "reading", ("Dune", 2)), copy("Children of Dune", "reading", ("Dune", 3), own: "")]
        let space = SeriesSpace(name: "Dune", author: nil, shelf: shelf, found: [])
        XCTAssertEqual(space.tiles.map(\.title), ["Dune", "Dune Messiah"])
        XCTAssertNil(SeriesSpace.addRestLabel(mine: space.mine, missing: space.missing.count))
    }

    func testKeepsAnotherAuthorsCopyOnlyWhenItsPlaceIsFree() {
        let shelf = [copy("Hunters of Dune", "finished", ("Dune", 7), author: "Brian Herbert"), copy("Other Dune", "finished", ("Dune", 2), author: "Somebody Else")]
        XCTAssertEqual(SeriesSpace(name: "Dune", author: "Frank Herbert", shelf: shelf, found: found).tiles.map(\.title),
                       ["Dune", "Dune Messiah", "Children of Dune", "Hunters of Dune"])
    }

    func testWordsTheButtonByWhatYouHave() {
        XCTAssertEqual(SeriesSpace.addRestLabel(mine: 0, missing: 6), "Add all 6 books")
        XCTAssertEqual(SeriesSpace.addRestLabel(mine: 2, missing: 1), "Add the other book")
    }

    func testNumbersTheTitlesAndLeavesAloneOneWithoutANumber() {
        let tiles = [book("Dune Messiah", 2), book("The Road to Dune", 2.5), book("The Road to Dune", nil)].map {
            SeriesSpace(name: "Dune", author: nil, shelf: [], found: [$0]).tiles.first?.numberedTitle
        }
        XCTAssertEqual(tiles, ["2. Dune Messiah", "2.5. The Road to Dune", "The Road to Dune"])
    }
}
