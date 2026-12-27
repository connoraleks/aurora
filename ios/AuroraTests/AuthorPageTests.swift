import XCTest
@testable import Aurora

/// The same made-up author and cases as src/domain/author-page.test.ts.
final class AuthorPageTests: XCTestCase {
    private typealias SeriesInfo = (name: String, position: Double?, count: Int?)

    private func id(_ title: String) -> UUID {
        let hash = title.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF_FFFF }
        return UUID(uuidString: String(format: "00000000-0000-4000-8000-%012lX", hash))!
    }

    private func own(_ title: String, _ status: String, _ series: SeriesInfo? = nil, rating: Int? = nil, pages: Int? = nil, fix: String? = nil, year: Int? = nil) -> ShelfEntry {
        let book = ShelfEntry.Book(
            id: id("b-" + title), title: title, authors: ["Ann Vale"], coverUrl: "https://covers.example/own.jpg", isbn13: nil,
            seriesName: series?.name, seriesPosition: series?.position, seriesCount: series?.count, pageCount: 300, publishedYear: year
        )
        return ShelfEntry(
            id: id("e-" + title), bookId: book.id, status: status, format: nil, progressPercent: 0, totalPages: pages, totalSeconds: nil, rating: rating,
            review: nil, reviewHasSpoilers: false, moods: [], pace: nil, finishedOn: nil, startedOn: nil, spoilerShield: false,
            updatedAt: "2026-01-01T00:00:00Z", book: book, seriesName: fix
        )
    }

    private func theirs(_ title: String, _ series: String? = nil, _ position: Double? = nil, year: Int = 2000, cover: Bool = true, bookId: UUID? = nil, shelf: String? = nil) -> BookCandidate {
        BookCandidate(
            title: title, subtitle: nil, authors: ["Ann Vale"], coverUrl: cover ? "https://covers.example/theirs.jpg" : nil, publishedYear: year, pageCount: 300,
            isbn13: nil, openLibraryId: "OL-\(title)", googleBooksId: nil, shelf: shelf, bookId: bookId, seriesName: series, seriesPosition: position
        )
    }

    private func space(_ mine: [ShelfEntry], _ catalog: [BookCandidate]) -> AuthorSpace {
        AuthorSpace(mine: mine, catalog: catalog, finished: AuthorSpace.readInSeries(mine))
    }

    private var harbor: [BookCandidate] {
        [theirs("The Lamp", "The Harbor", 1), theirs("The Rope", "The Harbor", 2), theirs("The Tide", "The Harbor", 3), theirs("The Bell", "The Harbor", 4)]
    }

    private func titles(_ tiles: [AuthorTile]) -> [String] { tiles.map(\.title) }

    // MARK: - The series

    func testASeriesIsInOrderWithYourBooksInPlaceOfTheCatalogs() {
        let s = space([own("The Rope", "reading", ("Harbor Series", 2, nil)), own("The Harbor I: The Lamp", "finished", ("Harbor Series", 1, nil))], harbor)
        XCTAssertEqual(s.series.count, 1)
        XCTAssertEqual(s.series.first?.name, "Harbor Series")
        XCTAssertEqual(s.series.first?.read, 1)
        XCTAssertEqual(s.series.first?.total, 4)
        let tiles = s.series.first?.tiles ?? []
        XCTAssertEqual(titles(tiles), ["The Harbor I: The Lamp", "The Rope", "The Tide", "The Bell"])
        XCTAssertEqual(tiles.map(\.status), ["finished", "reading", nil, nil])
        XCTAssertEqual(s.standalone, [])
    }

    func testUpNextIsTheBookAfterTheOnesYouveReadOrStarted() {
        let s = space([own("The Rope", "reading", ("Harbor", 2, nil)), own("The Lamp", "finished", ("Harbor", 1, nil))], harbor)
        XCTAssertEqual(s.upNext?.tile.title, "The Tide")
        XCTAssertEqual(s.upNext?.line, "Harbor, book 3")
    }

    func testNothingIsUpNextFromASeriesYouHaventStartedOrFinishedOrGaveUpOn() {
        XCTAssertNil(space([], harbor).upNext)
        XCTAssertNil(space([own("The Lamp", "want_to_read", ("Harbor", 1, nil))], harbor).upNext)
        XCTAssertNil(space([own("The Lamp", "finished", ("Harbor", 1, nil)), own("The Rope", "did_not_finish", ("Harbor", 2, nil))], harbor).upNext)
        let all = ["The Lamp", "The Rope", "The Tide", "The Bell"].enumerated().map { own($1, "finished", ("Harbor", Double($0 + 1), nil)) }
        XCTAssertNil(space(all, harbor).upNext)
    }

    func testTheSeriesYoureInTheMiddleOfLeads() {
        let s = space([own("Moth", "finished", ("Wings", 1, nil)), own("The Lamp", "reading", ("Harbor", 1, nil))], harbor + [theirs("Wasp", "Wings", 2)])
        XCTAssertEqual(s.series.map(\.name), ["Harbor", "Wings"])
        XCTAssertEqual(s.upNext?.tile.title, "The Rope")
    }

    func testTheCatalogSaysTheSeriesWhenYourCopyDoesntButNeverOverYourOwnFix() {
        let first = space([own("The Lamp", "finished")], harbor).series.first?.tiles.first
        XCTAssertEqual(first?.title, "The Lamp")
        XCTAssertEqual(first?.status, "finished")
        XCTAssertEqual(first?.position, 1)
        XCTAssertEqual(titles(space([own("The Lamp", "finished", fix: "")], harbor).standalone), ["The Lamp"])
    }

    func testYourCopyOfAnotherEditionIsKnownByTheIdSearchGave() {
        let s = space([own("Lampen", "finished")], [theirs("The Lamp", bookId: id("b-Lampen"), shelf: "finished")])
        XCTAssertEqual(titles(s.standalone), ["Lampen"])
    }

    func testTheCountsAreTheCatalogsAndIncludeTheSeriesOtherAuthors() {
        let s = AuthorSpace(mine: [own("The Rope", "finished", ("Harbor", 2, 9))], catalog: harbor, finished: ["harbor": 3])
        XCTAssertEqual(s.series.first?.read, 3)
        XCTAssertEqual(s.series.first?.total, 9)
    }

    func testOneBookOfASeriesStandsAmongTheOthers() {
        let s = space([], [theirs("Moth", "Wings", 1), theirs("Salt")])
        XCTAssertEqual(s.series, [])
        XCTAssertEqual(titles(s.standalone), ["Moth", "Salt"])
        XCTAssertEqual(s.standalone.map(\.position), [nil, nil])
    }

    func testALongSeriesOpensOnTheLastOneYouRead() {
        func place(_ read: String...) -> Int? { space(read.map { own($0, "finished") }, harbor).series.first?.place }
        XCTAssertEqual(place(), 0)
        XCTAssertEqual(place("The Lamp"), 0)
        XCTAssertEqual(place("The Lamp", "The Rope"), 1)
        XCTAssertEqual(place("The Lamp", "The Rope", "The Tide", "The Bell"), 3)
    }

    // MARK: - The header

    func testYourNumbers() {
        let s = space([own("Salt", "finished", rating: 9, pages: 412), own("Moth", "finished", rating: 8), own("Wasp", "reading")], [])
        XCTAssertEqual(s.numbers.read, 2)
        XCTAssertEqual(s.numbers.pages, 712)
        XCTAssertEqual(s.numbers.average, 4.3)
        XCTAssertEqual(s.numbers.shown.map(\.label), ["books read", "pages", "your average"])
        XCTAssertEqual(space([], harbor).numbers, AuthorSpace.Numbers())
        XCTAssertEqual(space([], harbor).numbers.shown, [])
    }

    func testYourCoversComeFirstInTheBannerAndThereIsNoneWithLessThanARow() {
        XCTAssertEqual(titles(space([own("Salt", "finished")], harbor).banner), ["Salt", "The Lamp", "The Rope", "The Tide", "The Bell"])
        XCTAssertEqual(space([], harbor).banner, [])
    }

    func testWhenTheAuthorWasBorn() {
        XCTAssertEqual(AuthorSpace.life("1947–"), "Born 1947")
        XCTAssertEqual(AuthorSpace.life("1835–1910"), "1835–1910")
        XCTAssertNil(AuthorSpace.life(nil))
    }

    // MARK: - The books on their own

    func testTheStandaloneBooksSort() {
        // First published in 2000, whatever year your copy is from.
        let tiles = space([own("The Moth", "finished", year: 1990)],
                          [theirs("Salt", year: 1980), theirs("The Moth"), theirs("Ash", year: 2010, cover: false)]).standalone
        XCTAssertEqual(titles(AuthorSort.read.sorted(tiles)), ["Salt", "The Moth", "Ash"])
        XCTAssertEqual(titles(AuthorSort.new.sorted(tiles)), ["Ash", "The Moth", "Salt"])
        XCTAssertEqual(titles(AuthorSort.title.sorted(tiles)), ["Ash", "The Moth", "Salt"])
        XCTAssertEqual(tiles.first { $0.title == "The Moth" }?.year, 2000)
    }

    func testTheWordsUnderACoverAndForVoiceOver() {
        let tiles = space([own("The Rope", "reading", ("Harbor", 2.5, nil))], Array(harbor.prefix(1))).series.first?.tiles ?? []
        XCTAssertEqual(tiles.map(\.seriesLabel), ["1", "2.5 · Reading"])
        XCTAssertEqual(tiles.map(\.spoken), ["The Lamp, book 1, Not in your library", "The Rope, book 2.5, Reading now"])
    }

    // MARK: - The website

    func testTheLinkToShare() {
        XCTAssertEqual(AuthorRoute(name: "Ann O'Vale / B").webURL(openLibraryKey: nil).absoluteString, "https://bookworms.live/authors/Ann%20O'Vale%20%2F%20B")
        XCTAssertEqual(AuthorRoute(name: "Ann Vale").webURL(openLibraryKey: "OL1A").absoluteString, "https://bookworms.live/authors/Ann%20Vale?key=OL1A")
    }

    func testTheWebsitesAnswer() throws {
        let json = """
        {"author": {"name": "Ann Vale", "openLibraryKey": "OL1A", "years": "1947–", "topWork": "Salt", "photoUrl": null}, "bio": "Writes about harbors.",
         "books": [{"title": "Salt", "subtitle": null, "authors": ["Ann Vale"], "coverUrl": null, "publishedYear": 1980, "pageCount": null, "isbn13": null,
           "openLibraryId": "OL2W", "googleBooksId": null, "shelf": "finished", "bookId": "00000000-0000-4000-8000-000000000001", "seriesName": "Harbor", "seriesPosition": 2.5},
          {"title": "Moth", "subtitle": null, "authors": ["Ann Vale"], "coverUrl": null, "publishedYear": null, "pageCount": null, "isbn13": null, "openLibraryId": "OL3W", "googleBooksId": null}],
         "friends": {"people": [{"id": "00000000-0000-4000-8000-000000000002", "username": "dana", "display_name": "Dana", "avatar_url": null}], "line": "Dana read Salt."}, "favorite": true}
        """
        let page = try JSONDecoder().decode(AuthorPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.bio, "Writes about harbors.")
        XCTAssertEqual(page.books.first?.bookId?.uuidString, "00000000-0000-4000-8000-000000000001")
        XCTAssertEqual(page.books.first?.seriesPosition, 2.5)
        XCTAssertNil(page.books.last?.seriesName)
        XCTAssertEqual(page.friends?.people.first?.displayName, "Dana")
        XCTAssertEqual(page.favorite, true)
    }
}
