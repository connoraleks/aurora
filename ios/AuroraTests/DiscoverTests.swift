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
