import XCTest
@testable import Aurora

private struct Book: BookcaseItem {
    let id = UUID()
    var status = "finished"
    var rating: Int?
    var finishedOn: String?
    var updatedAt = "2026-01-01T00:00:00+00:00"
    var progressPercent: Double = 0
    let bookcaseTitle: String
    var bookcaseAuthors: [String] = []
    var bookcaseCoverURL: URL? { nil }
    let bookcaseBookId = UUID()
    var bookcaseIsComic = false
    var bookcaseSeries: SeriesSource {
        SeriesSource(ownName: nil, ownPosition: nil, title: bookcaseTitle, subtitle: nil, catalogName: nil, catalogPosition: nil, catalogCount: nil)
    }
}

/// Mirrors src/domain/profile-bookcase.test.ts.
final class ProfileBookcaseTests: XCTestCase {
    private func decode(_ json: String) throws -> ProfileBookcase {
        try JSONDecoder().decode(ProfileBookcase.self, from: Data(json.utf8))
    }

    func testReadsTheServersRowFallingBackToTheDefaults() throws {
        XCTAssertEqual(try decode(#"{"arrange":"series","stack_series":true,"show_dates":false,"pinned":["series-dune","series-dune",""]}"#),
                       ProfileBookcase(arrange: .series, stackSeries: true, showDates: false, pinned: ["series-dune"]))
        XCTAssertEqual(try decode(#"{"arrange":"colour","pinned":null}"#), ProfileBookcase())
        XCTAssertEqual(try decode("{}"), ProfileBookcase())
    }

    func testKeepsPinsUniqueAndCapped() {
        let many = (0..<20).map { "series-\($0)" }
        XCTAssertEqual(ProfileBookcase.cleanPins(many + many).count, ProfileBookcase.maxPinned)
        XCTAssertEqual(ProfileBookcase.cleanPins(["a", "a", "", "b"]), ["a", "b"])
    }

    func testArrangesByStatusInsteadOfYearOnceTheDatesAreHidden() {
        XCTAssertEqual(ProfileBookcase().arrangement, LibraryArrangement(by: .status, order: .recent))
        XCTAssertEqual(ProfileBookcase(arrange: .year).arrangement, LibraryArrangement(by: .year, order: .recent))
        XCTAssertEqual(ProfileBookcase(arrange: .year, showDates: false).arrangeBy, .status)
        XCTAssertEqual(ProfileBookcase(arrange: .shelves, stackSeries: true).arrangement, LibraryArrangement(by: .shelves, order: .mine, stackSeries: true))
        XCTAssertEqual(ProfileBookcase(arrange: .author, showDates: false).arrangement, LibraryArrangement(by: .author, order: .recent))
    }

    func testMovesYearReadToStatusWhenTheDatesAreHiddenAndKeepsThemHidden() {
        XCTAssertEqual(ProfileBookcase(arrange: .year).showingDates(false), ProfileBookcase(arrange: .status, showDates: false))
        let hidden = ProfileBookcase(arrange: .series, showDates: false)
        XCTAssertEqual(hidden.arranged(by: .year), hidden)
        XCTAssertEqual(hidden.arranged(by: .author), ProfileBookcase(arrange: .author, showDates: false))
        XCTAssertEqual(hidden.showingDates(true), ProfileBookcase(arrange: .series, showDates: true))
    }

    func testPutsPinnedGroupsFirstInPinnedOrder() {
        let shelf = UUID()
        let sections = ["reading", "series-dune", "author-le-guin", Bookcase.shelfSectionId(shelf), Bookcase.singleAuthorsId]
            .map { Bookcase.Section<Book>(id: $0, title: $0, entries: []) }
        // The website pins a shelf by its lower-case id.
        let pins = ["shelf-\(shelf.uuidString.lowercased())", "series-dune", "series-gone"]
        XCTAssertEqual(Bookcase.pinSections(sections, pinned: pins).map(\.id),
                       [Bookcase.shelfSectionId(shelf), "series-dune", "reading", "author-le-guin", Bookcase.singleAuthorsId])
        XCTAssertEqual(Bookcase.pinSections(sections, pinned: []).map(\.id), sections.map(\.id))

        // Groups can be pinned, not statuses, years or "One book each".
        let choices = Bookcase.pinChoices(sections, pinned: pins)
        XCTAssertEqual(choices.map(\.id), ["shelf-\(shelf.uuidString.lowercased())", "series-dune", "author-le-guin"])
        XCTAssertEqual(choices.map(\.pinned), [true, true, false])
        XCTAssertFalse(Bookcase.pinnable("finished-2026"))
        XCTAssertFalse(Bookcase.pinnable(Bookcase.singleAuthorsId))
        XCTAssertTrue(Bookcase.pinnable("genre-fantasy"))
        XCTAssertFalse(Bookcase.pinnable(Bookcase.noGenreId))
    }

    func testPinsUpToTheLimitLettingGoOfPinsThatNoLongerShowFirst() throws {
        let one = ProfileBookcase(pinned: ["series-dune"])
        XCTAssertEqual(try one.pinning("author-le-guin", true, showing: []).get().pinned, ["series-dune", "author-le-guin"])
        XCTAssertEqual(try one.pinning("series-dune", false, showing: []).get().pinned, [])
        XCTAssertEqual(one.pinning("finished-2026", true, showing: []), .failure(.notPinnable))

        let full = (0..<ProfileBookcase.maxPinned).map { "series-\($0)" }
        XCTAssertEqual(ProfileBookcase(pinned: full).pinning("series-new", true, showing: full + ["series-new"]), .failure(.full))
        // "series-3" is gone from the bookcase: it makes room.
        let showing = full.filter { $0 != "series-3" } + ["series-new"]
        XCTAssertEqual(try ProfileBookcase(pinned: full).pinning("series-new", true, showing: showing).get().pinned, showing)
    }

    func testAStackOnAProfileIsTheStackNotYours() {
        let away = Bookcase.StackElsewhere(ref: .series("dune"), name: "Dune", count: 3, home: "finished-2026")
        XCTAssertEqual(Bookcase.elsewhereLabel(away, alone: false, homeTitle: "Read in 2026", own: false), "3 more in the “Dune” stack, under Read in 2026")
    }
}
