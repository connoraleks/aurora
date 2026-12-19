import XCTest
@testable import Aurora

/// The Search tab's local matching (mirrors src/domain/search.test.ts).
final class SearchMatchTests: XCTestCase {
    func testWordsDropAccentsApostrophesAndPunctuation() {
        XCTAssertEqual(SearchMatch.words("Don't Panic!"), ["dont", "panic"])
        XCTAssertEqual(SearchMatch.words("Éowyn's Song"), ["eowyns", "song"])
        XCTAssertEqual(SearchMatch.words("  "), [])
    }

    func testScoreRanksExactStartsTitleWordsThenAnywhere() {
        XCTAssertEqual(SearchMatch.score("doctor sleep", title: "Doctor Sleep"), 4)
        XCTAssertEqual(SearchMatch.score("doctor sl", title: "Doctor Sleep"), 3)
        XCTAssertEqual(SearchMatch.score("sleep doc", title: "Doctor Sleep"), 2)
        XCTAssertEqual(SearchMatch.score("king", title: "Doctor Sleep", others: ["Stephen King"]), 1)
        XCTAssertEqual(SearchMatch.score("doc king", title: "Doctor Sleep", others: ["Stephen King"]), 1)
    }

    func testEveryWordMustStartAWord() {
        XCTAssertEqual(SearchMatch.score("ing", title: "Doctor Sleep", others: ["Stephen King"]), 0)
        XCTAssertEqual(SearchMatch.score("doctor who", title: "Doctor Sleep"), 0)
        XCTAssertEqual(SearchMatch.score("", title: "Doctor Sleep"), 0)
    }

    func testAccentsAndApostrophesDontCount() {
        XCTAssertEqual(SearchMatch.score("eowyn", title: "Éowyn"), 4)
        XCTAssertEqual(SearchMatch.score("dont", title: "Don't Look Up"), 3)
    }

    func testBestPutsTitleMatchesFirstAndKeepsOrderOnTies() {
        let books = [("The Shining", "Stephen King"), ("Doctor Sleep", "Stephen King"), ("Piranesi", "Susanna Clarke"), ("The Way of Kings", "Brandon Sanderson")]
        let found = SearchMatch.best(books, limit: 10) { SearchMatch.score("king", title: $0.0, others: [$0.1]) }
        XCTAssertEqual(found.map(\.0), ["The Way of Kings", "The Shining", "Doctor Sleep"])
        XCTAssertEqual(SearchMatch.best(books, limit: 1) { SearchMatch.score("stephen", title: $0.0, others: [$0.1]) }.count, 1)
    }

    func testClubsMatchByNameOrDescription() {
        let clubs = [
            ClubSummary(id: UUID(), name: "Book Worms", description: "Sci-fi and fantasy", role: .member, memberCount: 5),
            ClubSummary(id: UUID(), name: "Office Reads", description: nil, role: .member, memberCount: 3),
        ]
        XCTAssertEqual(SearchMatch.clubs("worm", in: clubs).map(\.name), ["Book Worms"])
        XCTAssertEqual(SearchMatch.clubs("fantasy", in: clubs).map(\.name), ["Book Worms"])
        XCTAssertTrue(SearchMatch.clubs("zzz", in: clubs).isEmpty)
    }

    func testRememberPutsNewestFirstWithoutRepeats() {
        let list = ["dune", "piranesi"]
        XCTAssertEqual(SearchMatch.remember(" Piranesi ", in: list), ["Piranesi", "dune"])
        XCTAssertEqual(SearchMatch.remember("a", in: list), list)
        XCTAssertEqual(SearchMatch.remember("new", in: (0 ..< 8).map { "book \($0)" }).count, 8)
    }

    func testWithoutShownLeavesOutShelvedBooksListedAbove() {
        func candidate(_ title: String, shelf: String?) -> BookCandidate {
            BookCandidate(title: title, subtitle: nil, authors: ["Bram Stoker"], coverUrl: nil, publishedYear: nil,
                          pageCount: nil, isbn13: nil, openLibraryId: nil, googleBooksId: nil, shelf: shelf)
        }
        let results = [candidate("Dracula", shelf: "reading"), candidate("Dracula", shelf: nil), candidate("Dracula's Guest", shelf: "finished")]
        let shown: Set<String> = [SearchMatch.bookKey(title: "DRACULA", author: "bram stoker")]
        let left = SearchMatch.withoutShown(results, shown: shown)
        XCTAssertEqual(left.map { "\($0.title)/\($0.shelf ?? "nil")" }, ["Dracula/nil", "Dracula's Guest/finished"])
        XCTAssertEqual(SearchMatch.withoutShown(results, shown: []).count, 3)
        XCTAssertEqual(SearchMatch.bookKey(title: "Jane Eyre", author: "Charlotte Brontë"), SearchMatch.bookKey(title: "jane eyre!", author: "Charlotte Bronte"))
        XCTAssertEqual(SearchMatch.bookKey(title: "Dracula", author: nil), "dracula|")
    }

    func testScopesMatchTheWebsite() {
        XCTAssertEqual(SearchScope.allCases.map(\.title), ["All", "Books", "Comics", "People", "Clubs"])
    }
}
