import XCTest
@testable import Aurora

/// "Give to …" on a friend's bookcase: which books get it, and reading the website's answer.
/// The choices themselves are built and tested on the website (src/domain/give-a-book.test.ts).
final class GiveABookTests: XCTestCase {
    func testOnlyBooksTheyWantToReadCanBeGiven() {
        XCTAssertTrue(GiftFriend.canGive(status: "want_to_read", isComic: false))
        XCTAssertFalse(GiftFriend.canGive(status: "want_to_read", isComic: true))
        for status in ["reading", "finished", "did_not_finish"] {
            XCTAssertFalse(GiftFriend.canGive(status: status, isComic: false), status)
        }
    }

    func testReadsTheWebsitesAnswer() throws {
        struct Response: Decodable { let gift: BookGift }
        let json = """
        {"gift":{"friend":{"username":"priya","first_name":"Priya"},"book":{"id":"6f1c2a3e-1111-4a2b-9c3d-123456789abc","title":"The Lantern Keeper","authors":["Mara Ellison"],"cover_url":null},"choices":[{"id":"bookshop","kind":"Print book","store":"Bookshop.org","monogram":"B","detail":"Your message is printed on the packing slip","url":"https://bookshop.org/search?keywords=The%20Lantern%20Keeper%20Mara%20Ellison","referral":false},{"id":"kindle","kind":"Ebook","store":"Kindle","monogram":"Ki","detail":"Choose “Buy for others” and enter Priya's email","url":"javascript:alert(1)","referral":false}],"footnote":"Priya isn't told you looked. You buy from the store."}}
        """
        let gift = try JSONDecoder().decode(Response.self, from: Data(json.utf8)).gift
        XCTAssertEqual(gift.choices.map(\.kind), ["Print book", "Ebook"])
        XCTAssertEqual(gift.choices[0].destination?.host(), "bookshop.org")
        XCTAssertNil(gift.choices[1].destination, "only an https page is ever opened")
        XCTAssertEqual(gift.footnote, "Priya isn't told you looked. You buy from the store.")
    }
}
