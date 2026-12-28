import XCTest
@testable import Aurora

final class DiscoverTests: XCTestCase {
    func testSuggestionDecodesNewAndOldShapes() throws {
        let json = """
        {"key":"ol:OL1W","bookId":null,"candidate":{"title":"Piranesi","subtitle":null,"authors":["Susanna Clarke"],
         "coverUrl":null,"publishedYear":null,"pageCount":272,"isbn13":null,"openLibraryId":"OL1W","googleBooksId":null},
         "reason":"Trending","people":[],"rating":null,"pages":272,"moods":[],
         "genres":["fantasy"],"social":"Sam wants to read it","onShelf":true}
        """
        let s = try JSONDecoder().decode(Suggestion.self, from: Data(json.utf8))
        XCTAssertEqual(s.genres, ["fantasy"])
        XCTAssertEqual(s.social, "Sam wants to read it")
        XCTAssertTrue(s.onShelf)

        // Older servers leave the new fields out.
        let old = """
        {"key":"tx:a|b","candidate":{"title":"A","subtitle":null,"authors":["B"],"coverUrl":null,"publishedYear":null,
         "pageCount":null,"isbn13":null,"openLibraryId":null,"googleBooksId":null},"reason":"","people":[],"moods":[]}
        """
        let o = try JSONDecoder().decode(Suggestion.self, from: Data(old.utf8))
        XCTAssertEqual(o.genres, [])
        XCTAssertNil(o.social)
        XCTAssertFalse(o.onShelf)
    }

    func testPutsADismissedSuggestionBackWhereItWas() throws {
        func item(_ key: String) throws -> Suggestion {
            let json = """
            {"key":"\(key)","candidate":{"title":"\(key)","subtitle":null,"authors":["B"],"coverUrl":null,"publishedYear":null,
             "pageCount":null,"isbn13":null,"openLibraryId":null,"googleBooksId":null},"reason":"","people":[],"moods":[]}
            """
            return try JSONDecoder().decode(Suggestion.self, from: Data(json.utf8))
        }
        let (a, b, c) = (try item("a"), try item("b"), try item("c"))
        func row(_ id: String, _ items: [Suggestion]) -> SuggestionRow { SuggestionRow(id: id, title: id, note: nil, items: items) }
        func keys(_ rows: [SuggestionRow]) -> [[String]] { rows.map { $0.items.map(\.key) } }

        let before = [row("picked", [b]), row("loved", [a, b, c])]
        XCTAssertEqual(keys([row("loved", [a, c])].puttingBack(b, as: before)), [["b"], ["a", "b", "c"]])
        // Another was dismissed since, and stays away.
        XCTAssertEqual(keys([row("loved", [c])].puttingBack(b, as: before)), [["b"], ["c", "b"]])
        // Discover loaded again and has it already.
        XCTAssertEqual(keys(before.puttingBack(b, as: before)), keys(before))
    }

    func testSaysWhatDiscoverWillDo() {
        func said(_ choice: DismissChoice) -> String { choice.note(pages: 480, author: "Bram Stoker") }
        XCTAssertEqual(said(.notNow), "Hidden for a month.")
        XCTAssertEqual(said(.notInterested), "It won't be suggested again.")
        XCTAssertEqual(said(.notMyKind), "Fewer books like this from now on.")
        XCTAssertEqual(said(.tooLong), "Under 480 pages from now on.")
        XCTAssertEqual(said(.notThisAuthor), "Nothing more by Bram Stoker.")
    }

    /// What /api/v1/clubs/<id>/wishlists sends (src/lib/club-wishlists.ts).
    func testClubWishlistPageDecodes() throws {
        let json = """
        {"rows":[{"id":"member","title":"Jonah wants to read","note":"And 2 already in your library","items":[
          {"key":"tx:a|b","bookId":"0B1F6E1C-6F0D-4B0E-9B0E-2C2B7B7B7B7B","candidate":{"title":"A","subtitle":null,"authors":["B"],
           "coverUrl":null,"publishedYear":null,"pageCount":300,"isbn13":null,"openLibraryId":null,"googleBooksId":null},
           "reason":"","people":[],"rating":null,"pages":300,"moods":[],"genres":[],"social":null,
           "clubId":"0B1F6E1C-6F0D-4B0E-9B0E-2C2B7B7B7B7C"}]}],
         "note":null,"privacy":"The club sees what's on it."}
        """
        let page = try JSONDecoder().decode(ClubWishlistPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.rows.map(\.title), ["Jonah wants to read"])
        XCTAssertEqual(page.rows[0].items[0].candidate.title, "A")
        XCTAssertNil(page.note)
        XCTAssertEqual(page.privacy, "The club sees what's on it.")
    }

    /// What /api/v1/awards/<award> sends (src/lib/awards.ts).
    func testAwardPageDecodes() throws {
        func item(_ title: String, _ reason: String, _ shelf: String?) -> String {
            """
            {"key":"tx:a|b","bookId":null,"candidate":{"title":"\(title)","subtitle":null,"authors":["B"],"coverUrl":null,"publishedYear":null,
             "pageCount":null,"isbn13":null,"openLibraryId":null,"googleBooksId":null},"reason":"\(reason)","people":[],"rating":null,"pages":null,
             "moods":[],"genres":[],"social":null,"whole":true,"runnerUp":true\(shelf.map { ",\"shelf\":\"\($0)\",\"onShelf\":\($0 == "want_to_read")" } ?? "")}
            """
        }
        let json = """
        {"name":"Pulitzer Prize","about":"Since 1917.","site":"https://www.pulitzer.org","category":"fiction","view":"years","decade":2010,
         "categories":[{"slug":"fiction","name":"Fiction"}],"decades":[2020,2010],"read":1,"total":98,
         "rows":[{"id":"award","title":"2012","note":"No prize was given this year","items":[\(item("Read", "Finalist", "finished")),\(item("Wanted", "Finalist", "want_to_read")),\(item("New", "Finalist", nil))]}]}
        """
        let page = try JSONDecoder().decode(AwardPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.decades, [2020, 2010])
        XCTAssertEqual(page.rows[0].note, "No prize was given this year")
        XCTAssertEqual(page.rows[0].items.map(\.shelfLabel), ["Read", nil, nil])
        XCTAssertEqual(page.rows[0].items.map(\.onShelf), [false, true, false])
        XCTAssertTrue(page.rows[0].items.allSatisfy(\.whole))
        XCTAssertTrue(page.rows[0].items.allSatisfy(\.runnerUp))
        XCTAssertEqual(Awards.readLine(page.read, of: page.total), "You've read 1 of 98 winners")
        XCTAssertEqual(Awards.readLine(1, of: 1), "You've read 1 of 1 winner")
    }

    func testAnAwardsPageOpensFromItsAddress() {
        XCTAssertEqual(AppNotification.destination(forPath: "/shelf/discover/awards"), .awards)
        XCTAssertEqual(AppNotification.destination(forPath: "/shelf/discover/awards/hugo?decade=1990"), .award("hugo"))
        XCTAssertEqual(AppNotification.destination(forPath: "/shelf?shelf=lending"), .myLending)
    }

    func testTasteUsesDatabaseColumnNames() throws {
        let taste = ReaderTaste(genres: ["fantasy"], avoidGenres: ["horror"], maxPages: 450, loved: [])
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(taste)) as? [String: Any]
        XCTAssertEqual(object?["avoid_genres"] as? [String], ["horror"])
        XCTAssertEqual(object?["max_pages"] as? Int, 450)
    }

    func testGenreListMatchesTheWebsite() {
        XCTAssertEqual(Genres.all.count, 32)
        XCTAssertEqual(Set(Genres.popular).subtracting(Genres.all.map(\.slug)), [])
    }
}
