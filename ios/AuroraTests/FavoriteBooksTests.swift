import XCTest
@testable import Aurora

/// The same cases as src/domain/favorite-books.test.ts.
private struct Shelved: BookcaseItem {
    let id = UUID()
    var status = "finished"
    var rating: Int?
    var finishedOn: String?
    var updatedAt = "2026-12-01T00:00:00Z"
    var progressPercent: Double = 0
    let bookcaseTitle: String
    var bookcaseAuthors = ["Stephen King"]
    var cover = true
    var series: (name: String, position: Double)?
    var named: TitleSeries?
    let bookcaseBookId = UUID()
    var bookcaseIsComic: Bool { false }
    var bookcaseCoverURL: URL? { cover ? URL(string: "https://covers.test/\(bookcaseBookId).jpg") : nil }
    var bookcaseSeries: SeriesSource {
        SeriesSource(ownName: nil, ownPosition: nil, named: named, title: bookcaseTitle,
                     catalogName: series?.name, catalogPosition: series?.position, catalogCount: nil)
    }

    init(_ title: String, status: String = "finished", rating: Int? = nil, author: String = "Stephen King", cover: Bool = true, series: (String, Double)? = nil) {
        bookcaseTitle = title
        self.status = status
        self.rating = rating
        bookcaseAuthors = [author]
        self.cover = cover
        self.series = series.map { (name: $0.0, position: $0.1) }
    }

    static func == (a: Shelved, b: Shelved) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

final class FavoriteBooksTests: XCTestCase {
    private func picked(_ shelf: [Shelved], authors: [String] = [], series: [String] = [], top: [SpaceBook] = []) -> FavoriteBooks {
        FavoriteBooks(topBooks: top, favorites: Favorites(authors: authors, series: series), shelf: shelf)
    }

    func testStacksAnAuthorsBooksBestFirstAndCountsTheOnesRead() {
        let shelf = [
            Shelved("Cell", rating: 4), Shelved("It", rating: 10), Shelved("Holly", status: "want_to_read"), Shelved("Misery", status: "reading"),
            Shelved("Carrie", rating: 8), Shelved("Dune", rating: 10, author: "Frank Herbert"),
        ]
        let authors = picked(shelf, authors: ["stephen king"]).authors
        XCTAssertEqual(authors.count, 1)
        XCTAssertEqual(authors[0].books.map(\.title), ["It", "Carrie", "Cell", "Misery"])
        XCTAssertEqual(authors[0].name, "stephen king")
        XCTAssertEqual(authors[0].detail, "3 read")
    }

    func testPutsABookWithoutACoverBehindAndSaysHowManyWhenNoneIsRead() {
        let shelf = [Shelved("It", status: "want_to_read", cover: false), Shelved("Cujo", status: "want_to_read")]
        let authors = picked(shelf, authors: ["Stephen King"]).authors
        XCTAssertEqual(authors[0].books.map(\.title), ["Cujo", "It"])
        XCTAssertEqual(authors[0].detail, "2 books")
    }

    func testShowsASeriesInReadingOrderWithHowMuchOfItIsInTheLibrary() {
        let name = "The Three-Body Problem"
        let shelf = [
            Shelved("Death's End", status: "want_to_read", series: (name, 3)), Shelved("The Dark Forest", series: (name, 2)),
            Shelved("The Three-Body Problem", series: (name, 1)),
        ]
        let series = picked(shelf, series: ["Three-Body Problem"]).series
        XCTAssertEqual(series[0].books.map(\.title), ["The Three-Body Problem", "The Dark Forest", "Death's End"])
        XCTAssertEqual(series[0].detail, "3 in library")
    }

    func testFindsASeriesTheCatalogHasTwoNamesForByEither() {
        let own = "The Three-Body Problem", past = "Remembrance of Earth's Past"
        var shelf = [Shelved("The Dark Forest", series: (own, 2)), Shelved(own, series: (past, 1)),
                     Shelved("The Redemption of Time", author: "Baoshu", series: (past, 4))]
        let named = SeriesShelf.titleSeries(shelf)
        for i in shelf.indices { shelf[i].named = named[shelf[i].id] }
        let series = picked(shelf, series: [own, past]).series
        XCTAssertEqual(series.map(\.key), ["threebodyproblem", "threebodyproblem"])
        XCTAssertEqual(series.map(\.detail), ["3 in library", "3 in library"])
        XCTAssertEqual(series[0].books.map(\.title), [own, "The Dark Forest", "The Redemption of Time"])
    }

    func testKeepsAFavoriteWithNoBookOnTheShelfAsAName() {
        let books = picked([], authors: ["Ursula K. Le Guin"], series: ["Earthsea"])
        XCTAssertTrue(books.authors.isEmpty)
        XCTAssertTrue(books.series.isEmpty)
        XCTAssertEqual(books.otherAuthors, ["Ursula K. Le Guin"])
        XCTAssertEqual(books.otherSeries, ["Earthsea"])
    }

    func testTheBannerStartsWithTheTop8ThenFavoritesInTurnThenTheBestRated() {
        let it = Shelved("It", rating: 10)
        let shelf = [
            it, Shelved("Carrie", rating: 8), Shelved("1984", rating: 9, author: "George Orwell"), Shelved("Emma", rating: 6, author: "Jane Austen"),
            Shelved("Persuasion", rating: 7, author: "Jane Austen"), Shelved("Later", status: "want_to_read", author: "Someone"),
        ]
        let top = [
            SpaceBook(id: UUID(), title: "Dune", authors: [], coverUrl: "https://covers.test/dune.jpg"),
            SpaceBook(id: it.bookcaseBookId, title: "It", authors: [], coverUrl: "https://covers.test/it.jpg"),
        ]
        XCTAssertEqual(picked(shelf, authors: ["Stephen King", "George Orwell"], top: top).banner.map(\.title), ["Dune", "It", "1984", "Carrie", "Persuasion", "Emma"])
    }

    func testTheBannerIsEmptyWithLessThanARowSkipsBareBooksAndStopsAtItsLimit() {
        func some(_ n: Int) -> [Shelved] { (0..<n).map { Shelved("b\($0)") } }
        XCTAssertTrue(picked(some(4)).banner.isEmpty)
        XCTAssertTrue(picked(some(4) + [Shelved("bare", cover: false)]).banner.isEmpty)
        XCTAssertEqual(picked(some(30)).banner.count, FavoriteBooks.bannerMax)
    }

    func testTheHeadersNumbersLeaveOutZerosAndEverythingForSomeoneWhoCantSeeTheReading() {
        func summary(_ all: Int, _ year: Int) -> ReaderSummary { ReaderSummary(booksThisYear: year, booksAllTime: all, streak: 0, daysThisWeek: 0) }
        let statuses = ["reading", "reading", "finished"]
        XCTAssertEqual(BigNumber.header(summary: summary(57, 22), statuses: statuses, trophies: 15), [
            BigNumber(value: 57, label: "books read", opens: .books), BigNumber(value: 22, label: "this year", opens: .year),
            BigNumber(value: 2, label: "reading now", opens: .reading), BigNumber(value: 15, label: "trophies", opens: .trophies),
        ])
        XCTAssertEqual(BigNumber.header(summary: summary(1, 0), statuses: [], trophies: 1),
                       [BigNumber(value: 1, label: "book read", opens: .books), BigNumber(value: 1, label: "trophy", opens: .trophies)])
        XCTAssertEqual(BigNumber.header(summary: nil, statuses: statuses, trophies: 15), [])
    }

    func testThisYearsBooksHaveNoListForAReaderWhoHidesWhenTheyRead() {
        let summary = ReaderSummary(booksThisYear: 2, booksAllTime: 3, streak: 0, daysThisWeek: 0)
        XCTAssertEqual(BigNumber.header(summary: summary, statuses: [], trophies: 0, datesShown: false).map(\.opens), [.books, nil])
    }
}
