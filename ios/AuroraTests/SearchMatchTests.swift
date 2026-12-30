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

    func testTwoWordsWrittenTogetherAreTheSame() {
        XCTAssertEqual(SearchMatch.score("spiderman", title: "Spider-Man"), 4)
        XCTAssertEqual(SearchMatch.score("spiderman blue", title: "Spider-Man: Blue"), 4)
        XCTAssertEqual(SearchMatch.score("spiderman", title: "The Amazing Spider-Man"), 2)
        XCTAssertEqual(SearchMatch.score("spider man", title: "Spiderman"), 4)
        XCTAssertEqual(SearchMatch.score("spiderman", title: "Origins", others: ["Spider-Man"]), 1)
        XCTAssertEqual(SearchMatch.score("theme", title: "The Mexican"), 0)
    }

    func testATitlesLeadingTheOrANeedntBeTyped() {
        XCTAssertEqual(SearchMatch.score("hobbit", title: "The Hobbit"), 4)
        XCTAssertEqual(SearchMatch.score("game of th", title: "A Game of Thrones"), 3)
        XCTAssertEqual(SearchMatch.score("the hob", title: "The Hobbit"), 3)
        XCTAssertEqual(SearchMatch.score("the", title: "The"), 4)
        XCTAssertEqual(SearchMatch.score("hobbit", title: "In the Hobbit"), 2)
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

    /// The same cases as searchSays in src/domain/search.test.ts.
    func testWhatASearchForABookSays() {
        XCTAssertEqual(SearchMatch.says(.idle, found: 0), "Searching…")
        XCTAssertEqual(SearchMatch.says(.loading, found: 0), "Searching…")
        XCTAssertEqual(SearchMatch.says(.loading, found: 0, listed: 3), "Searching…")
        XCTAssertEqual(SearchMatch.says(.loading, found: 2), "")
        XCTAssertEqual(SearchMatch.says(.done, found: 0), "No books match. Try fewer words.")
        XCTAssertEqual(SearchMatch.says(.done, found: 0, listed: 1), "")
        XCTAssertEqual(SearchMatch.says(.done, found: 4), "")
        XCTAssertEqual(SearchMatch.says(.failed, found: 0), "Book search isn't responding. Try again in a moment.")
        XCTAssertEqual(SearchMatch.says(.failed, found: 5), "Book search isn't responding. Try again in a moment.")
        XCTAssertEqual(SearchMatch.says(.done, found: 0, orElse: "add it by hand below"), "No books match. Try fewer words, or add it by hand below.")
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

    private func shelf(_ books: [(title: String, authors: [String])]) throws -> [ShelfEntry] {
        let rows: [[String: Any]] = books.map { b in
            let id = UUID().uuidString
            return ["id": UUID().uuidString, "book_id": id, "status": "finished", "progress_percent": 100, "review_has_spoilers": false,
                    "moods": [String](), "spoiler_shield": true, "updated_at": "2026-12-01T00:00:00Z",
                    "book": ["id": id, "title": b.title, "authors": b.authors]]
        }
        return try JSONDecoder().decode([ShelfEntry].self, from: JSONSerialization.data(withJSONObject: rows))
    }

    func testInitialsMatchTogetherOrApart() {
        XCTAssertGreaterThan(SearchMatch.authorScore("jk rowling", name: "J. K. Rowling"), 0)
        XCTAssertGreaterThan(SearchMatch.authorScore("j k rowling", name: "JK Rowling"), 0)
        XCTAssertGreaterThan(SearchMatch.authorScore("ste ki", name: "Stephen King"), 0)
        XCTAssertEqual(SearchMatch.authorScore("ing", name: "Stephen King"), 0)
        XCTAssertGreaterThan(SearchMatch.authorScore("jrr", name: "J.R.R. Tolkien"), 0)
        XCTAssertGreaterThan(SearchMatch.authorScore("j tolkien", name: "J.R.R. Tolkien"), 0)
        XCTAssertGreaterThan(SearchMatch.authorScore("ursula le gu", name: "Ursula K. Le Guin"), 0)
        XCTAssertEqual(SearchMatch.authorScore("jk rowling", name: "J. R. Rowling"), 0)
    }

    func testAuthorKeyFoldsSpellings() {
        XCTAssertEqual(SearchMatch.authorKey("J.R.R. Tolkien"), SearchMatch.authorKey("j r r tolkien"))
        XCTAssertEqual(SearchMatch.authorKey("Gabriel García Márquez"), "gabriel garcia marquez")
        XCTAssertEqual(SearchMatch.authorKey("Flann O'Brien"), "flann obrien")
        XCTAssertEqual(SearchMatch.authorKey("R. J. Okafor"), SearchMatch.authorKey("R.J. okafor"))
        XCTAssertEqual(SearchMatch.authorKey("Charlotte Brontë"), "charlotte bronte")
        XCTAssertNotEqual(SearchMatch.authorKey("Anne Brontë"), SearchMatch.authorKey("Charlotte Brontë"))
    }

    func testLibraryAuthorsAreDistinctWithCountsBestMatchThenMostBooks() throws {
        let entries = try shelf([
            ("It", ["Stephen King"]), ("Jane Eyre", ["Charlotte Brontë"]), ("Villette", ["Charlotte Bronte"]),
            ("The Talisman", ["Stephen King", "Peter Straub", "Stephen King"]), ("A Brief History", ["Stephen Hawking"]), ("King", ["Ann Lee"]),
        ])
        XCTAssertEqual(SearchMatch.libraryAuthors("stephen", in: entries), [LibraryAuthor(name: "Stephen King", count: 2), LibraryAuthor(name: "Stephen Hawking", count: 1)])
        XCTAssertEqual(SearchMatch.libraryAuthors("bronte", in: entries), [LibraryAuthor(name: "Charlotte Brontë", count: 2)])
        // A title isn't an author, and the middle of a name isn't a match.
        XCTAssertEqual(SearchMatch.libraryAuthors("king", in: entries).map(\.name), ["Stephen King"])
        XCTAssertEqual(SearchMatch.libraryAuthors("stephen", in: entries, limit: 1).count, 1)
        XCTAssertTrue(SearchMatch.libraryAuthors("", in: entries).isEmpty)
        XCTAssertEqual(SearchMatch.books(by: "charlotte bronte", in: entries).map(\.book.title), ["Jane Eyre", "Villette"])
        XCTAssertEqual(SearchMatch.books(by: "Peter Straub", in: entries).map(\.book.title), ["The Talisman"])
        XCTAssertTrue(SearchMatch.books(by: "…", in: entries).isEmpty)
    }

    /// The same cases as libraryAuthors in src/domain/author-search.test.ts.
    func testLibraryAuthorsCountFirstAuthorsOnly() throws {
        let entries = try shelf([
            ("It", ["Stephen King"]), ("The Shining", ["Stephen King"]), ("The Talisman", ["Stephen King", "Peter Straub"]),
            ("The Beekeeper's Apprentice", ["Laurie R. King"]), ("Piranesi", ["Susanna Clarke"]), ("No author", []),
        ])
        XCTAssertEqual(SearchMatch.libraryAuthors("king", in: entries), [LibraryAuthor(name: "Stephen King", count: 3), LibraryAuthor(name: "Laurie R. King", count: 1)])
        // A co-author who is never first isn't listed.
        XCTAssertEqual(SearchMatch.libraryAuthors("straub", in: entries), [])
        XCTAssertEqual(SearchMatch.libraryAuthors("zz", in: entries), [])
    }

    func testAuthorsListYoursFirstWithoutRepeats() {
        func author(_ name: String, years: String? = nil, work: String? = nil) -> AuthorSummary {
            AuthorSummary(name: name, openLibraryKey: "OL1A", years: years, topWork: work, photoUrl: nil)
        }
        let list = SearchMatch.authors(
            library: [LibraryAuthor(name: "Zadie Smith", count: 1), LibraryAuthor(name: "Ali Smith", count: 3)],
            catalog: [author("Wilbur Smith", years: "1933–2021", work: "River God"), author("ZADIE SMITH", years: "1975–", work: "White Teeth"), author("Wilbur  Smith"), author("Dodie Smith")]
        )
        XCTAssertEqual(list.map(\.name), ["Zadie Smith", "Ali Smith", "Wilbur Smith", "Dodie Smith"])
        XCTAssertEqual(list.map(\.facts), ["1975– · 1 book in your library", "3 books in your library", "1933–2021 · Wrote River God", ""])
        XCTAssertEqual(list.first?.route.openLibraryKey, "OL1A")
    }

    func testAuthorAnswersDecode() throws {
        let json = #"{"name":"Zadie Smith","openLibraryKey":null,"years":"1975–","photoUrl":null}"#
        let author = try JSONDecoder().decode(AuthorSummary.self, from: Data(json.utf8))
        XCTAssertEqual(author.years, "1975–")
        XCTAssertNil(author.topWork)
    }

    func testScopesMatchTheWebsite() {
        XCTAssertEqual(SearchScope.allCases.map(\.title), ["Top Results", "Books", "Series", "Comics", "Authors", "People", "Clubs"])
    }

    func testPlacesMatchByTitleOrKeyword() {
        XCTAssertEqual(SearchMatch.places("import"), [.importBooks, .importFile])
        XCTAssertEqual(SearchMatch.places("goodreads"), [.importBooks])
        XCTAssertEqual(SearchMatch.places("storygraph csv"), [.importBooks])
        XCTAssertEqual(SearchMatch.places("password"), [.settings])
        XCTAssertEqual(SearchMatch.places("theme"), [.theme])
        XCTAssertEqual(SearchMatch.places("dark mode"), [.theme])
        XCTAssertEqual(SearchMatch.places("pulitzer"), [.awards])
        XCTAssertEqual(SearchMatch.places("background"), [.theme])
        XCTAssertEqual(SearchMatch.places("whats new"), [.whatsNew])
        XCTAssertEqual(SearchMatch.places("epub"), [.importFile])
        XCTAssertEqual(SearchMatch.places("m4b"), [.importFile])
        XCTAssertEqual(SearchMatch.places("mp3"), [.importFile])
        // Also the start of "audiobookshelf", the home server that keeps them.
        XCTAssertEqual(SearchMatch.places("audiobook"), [.importFile, .places, .audible])
        XCTAssertEqual(SearchMatch.places("goal"), [.readingGoal, .clubGoal])
        XCTAssertEqual(SearchMatch.places("daily goal"), [.readingGoal])
        // A title with the words in it comes before one that only has them as keywords.
        XCTAssertEqual(SearchMatch.places("club"), [.clubGoal, .startClub])
    }

    func testPlacesNeedTwoLettersEveryWordAndStopAtThree() {
        XCTAssertEqual(SearchMatch.places("i"), [])
        XCTAssertEqual(SearchMatch.places(" i "), [])
        XCTAssertEqual(SearchMatch.places("import settings"), [])
        XCTAssertEqual(SearchMatch.places("ettings"), [])
        XCTAssertEqual(SearchMatch.places("re").count, 3)
        for place in SearchPlace.allCases {
            XCTAssertEqual(SearchMatch.places(place.title).first, place)
        }
    }
}
