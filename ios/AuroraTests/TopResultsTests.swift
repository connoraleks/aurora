import XCTest
@testable import Aurora

/// The same cases as src/domain/top-results.test.ts.
final class TopResultsTests: XCTestCase {
    private func group(_ kind: TopResults.Kind, _ entries: [(String, Int)], own: Bool = false) -> TopResults.Group<String> {
        TopResults.Group(kind: kind, entries: entries.map { TopResults.Entry(item: $0.0, score: $0.1, own: own) })
    }

    private func author(_ name: String) -> AuthorMatch { AuthorMatch(name: name, inLibrary: 0, catalog: nil) }

    func testLeadsWithTheBestOfEachKindBestFitFirstThenTheRest() {
        XCTAssertEqual(TopResults.list([
            group(.book, [("Dune Messiah", 3), ("Dune: House Atreides", 3), ("The Road to Dune", 2)]),
            group(.series, [("Dune (series)", 4), ("Legends of Dune", 2)]),
            group(.library, [("Dune", 4), ("Children of Dune", 2)], own: true),
            group(.author, [("Frank Herbert", 2)]),
        ]), ["Dune", "Dune (series)", "Dune Messiah", "Frank Herbert", "Dune: House Atreides", "Children of Dune", "Legends of Dune", "The Road to Dune"])
    }

    func testAnAuthorGoesBeforeTheirBooksWhenYouTypedTheirName() {
        XCTAssertEqual(TopResults.list([
            group(.library, [("Misery", 1)], own: true),
            group(.book, [("The Stand", 1), ("It", 1)]),
            group(.author, [("Stephen King", 4)]),
        ]), ["Stephen King", "Misery", "The Stand", "It"])
    }

    func testWhatsYoursGoesBeforeAStrangerThatFitsAsWell() {
        XCTAssertEqual(TopResults.list([
            group(.series, [("Import Tuners", 3)]), group(.place, [("Import from Goodreads and more", 3)], own: true),
        ]), ["Import from Goodreads and more", "Import Tuners"])
    }

    func testKeepsEachKindsOwnOrderAndTakesOnlyTheFirstFewOfIt() {
        let many = (0 ..< 12).map { ("Book \($0)", $0 == 3 ? 4 : 1) }
        XCTAssertEqual(TopResults.list([group(.book, many), group(.place, [("A", 1), ("B", 1), ("C", 1)])]), many.prefix(8).map(\.0) + ["A", "B"])
        XCTAssertEqual(TopResults.list([group(.book, [])]), [])
    }

    func testTakesTheCatalogsWordForAMatchItCantSee() {
        XCTAssertEqual(TopResults.foundScore("dune", title: "Dune"), 4)
        XCTAssertEqual(TopResults.foundScore("9780441013593", title: "Dune"), 1)
    }

    func testALastNameOnItsOwnCountsLikeTheStartOfATitle() {
        XCTAssertEqual(TopResults.authorScore("tolkien", name: "J.R.R. Tolkien", inLibrary: 0, reads: 90_000), 3)
        XCTAssertEqual(TopResults.authorScore("le guin", name: "Ursula K. Le Guin", inLibrary: 0, reads: 20_000), 3)
        XCTAssertEqual(TopResults.authorScore("stephen king", name: "Stephen King", inLibrary: 0, reads: 90_000), 4)
        XCTAssertEqual(TopResults.authorScore("step", name: "Stephen King", inLibrary: 0, reads: 90_000), 3)
    }

    func testANamesakeNobodyReadsWaitsUnlessYouHaveTheirBooksOrTypedTheWholeName() {
        XCTAssertEqual(TopResults.authorScore("dune", name: "J. Dune", inLibrary: 0, reads: 12), 1)
        XCTAssertEqual(TopResults.authorScore("dune", name: "J. Dune", inLibrary: 1, reads: 12), 3)
        XCTAssertEqual(TopResults.authorScore("jane dune", name: "Jane Dune", inLibrary: 0, reads: 12), 4)
    }

    func testAPersonFitsByTheirNameOrUsername() {
        XCTAssertEqual(TopResults.personScore("maya", name: "Maya Ortiz", username: "bookish_maya"), 3)
        XCTAssertEqual(TopResults.personScore("@bookish_maya", name: "Maya Ortiz", username: "bookish_maya"), 4)
        XCTAssertEqual(TopResults.personScore("zzz", name: "Maya Ortiz", username: "bookish_maya"), 1)
    }

    func testOffersTheAuthorOfTheBestTitleWhenNoAuthorFits() {
        let titles: [(score: Int, author: String?)] = [(3, "Brian Herbert"), (4, "Frank Herbert")]
        XCTAssertEqual(TopResults.authorOfTop(fits: [], titles: titles), "Frank Herbert")
        XCTAssertEqual(TopResults.authorOfTop(fits: [1], titles: titles), "Frank Herbert")
        XCTAssertNil(TopResults.authorOfTop(fits: [3], titles: titles))
        XCTAssertNil(TopResults.authorOfTop(fits: [], titles: [(2, "Frank Herbert")]))
        XCTAssertNil(TopResults.authorOfTop(fits: [], titles: [(4, nil)]))
    }

    func testPutsThatAuthorFirstOnce() {
        let list = [TopResults.Entry(item: author("J. Dune"), score: 1), TopResults.Entry(item: author("Frank Herbert"), score: 1)]
        let with = TopResults.with(authorOfTop: "frank herbert", in: list, make: author)
        XCTAssertEqual(with.map(\.item.name), ["Frank Herbert", "J. Dune"])
        XCTAssertEqual(with.map(\.score), [2, 1])
        XCTAssertEqual(TopResults.with(authorOfTop: nil, in: list, make: author).count, 2)
    }
}
