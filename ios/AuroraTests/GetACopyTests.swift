import XCTest
@testable import Aurora

/// "Get a copy" on the book page: reading the website's card, what a phone outside the US
/// App Store may show, and where a free ebook may be fetched from. The card itself is built
/// and tested on the website (src/domain/get-a-copy.test.ts).
final class GetACopyTests: XCTestCase {
    private struct Response: Decodable { let card: GetACopy? }

    private func card(_ json: String) throws -> GetACopy? {
        try JSONDecoder().decode(Response.self, from: Data(json.utf8)).card
    }

    // Exactly what GET /api/v1/books/:id/copies sends for a public-domain classic, a Tor
    // book and a book we know nothing about.
    private static let classic = """
    {"card":{"note":{"tone":"good","lead":"Free to read.","text":"This book is in the public domain in the US.","purchase":false},"freeEbook":{"source":"standard_ebooks","name":"Standard Ebooks","pageUrl":"https://standardebooks.org/ebooks/jane-austen/pride-and-prejudice","downloadUrl":"https://standardebooks.org/ebooks/jane-austen/pride-and-prejudice/downloads/jane-austen_pride-and-prejudice.epub"},"groups":[{"key":"free","title":"Also free","purchase":false,"note":null,"links":[{"id":"gutenberg","name":"Project Gutenberg","monogram":"PG","detail":"Ebook · plainer edition","url":"https://www.gutenberg.org/ebooks/1342","tag":"free","tagLabel":"Free"},{"id":"librivox","name":"LibriVox","monogram":"LV","detail":"Audiobook · read by volunteers","url":"https://librivox.org/253","tag":"free","tagLabel":"Free"}]},{"key":"ebook","title":"Ebook","purchase":true,"note":null,"links":[{"id":"bookshop","name":"Bookshop.org","monogram":"B","detail":"Supports local bookshops","url":"https://bookshop.org/search?keywords=Pride%20and%20Prejudice%20Jane%20Austen","tag":"check","tagLabel":"Check store"},{"id":"kobo","name":"Kobo","monogram":"K","detail":"Biggest catalogue","url":"https://www.kobo.com/search?query=Pride%20and%20Prejudice%20Jane%20Austen","tag":"check","tagLabel":"Check store"},{"id":"ebooks_com","name":"eBooks.com","monogram":"e","detail":"Labels DRM-free clearly","url":"https://www.ebooks.com/en-us/searchapp/searchresults.net?term=Pride%20and%20Prejudice%20Jane%20Austen","tag":"check","tagLabel":"Check store"}]},{"key":"audiobook","title":"Audiobook","purchase":true,"note":null,"links":[{"id":"libro_fm","name":"Libro.fm","monogram":"L","detail":"Every audiobook is DRM-free","url":"https://libro.fm/search?q=Pride%20and%20Prejudice%20Jane%20Austen","tag":"drm_free","tagLabel":"DRM-free"}]}],"foldPurchases":true,"purchaseFootnote":"Bought an ebook? Download the file on your iPhone and choose Open in Book Worms. Book Worms doesn't sell books; you buy from the store."}}
    """

    private static let tor = """
    {"card":{"note":{"tone":"good","lead":"Usually works in Book Worms.","purchase":true,"text":"Tor sells its ebooks without DRM. Check the store page says DRM-free before you buy."},"freeEbook":null,"groups":[{"key":"ebook","title":"Ebook","purchase":true,"note":null,"links":[{"id":"bookshop","name":"Bookshop.org","monogram":"B","detail":"Supports local bookshops","url":"https://bookshop.org/search?keywords=The%20Way%20of%20Kings%20Brandon%20Sanderson","tag":"usually_drm_free","tagLabel":"Usually DRM-free"}]},{"key":"audiobook","title":"Audiobook","purchase":true,"note":null,"links":[{"id":"libro_fm","name":"Libro.fm","monogram":"L","detail":"Every audiobook is DRM-free","url":"https://libro.fm/search?q=The%20Way%20of%20Kings%20Brandon%20Sanderson","tag":"drm_free","tagLabel":"DRM-free"}]}],"foldPurchases":false,"purchaseFootnote":"Bought an ebook?"}}
    """

    func testReadsTheWebsitesCard() throws {
        let card = try XCTUnwrap(card(Self.classic))
        XCTAssertEqual(card.note?.lead, "Free to read.")
        XCTAssertEqual(card.freeEbook?.name, "Standard Ebooks")
        XCTAssertEqual(card.groups.map(\.key), ["free", "ebook", "audiobook"])
        XCTAssertEqual(card.freeGroups.map(\.key), ["free"])
        XCTAssertEqual(card.shops.map(\.key), ["ebook", "audiobook"])
        XCTAssertEqual(card.shopCount, 4)
        XCTAssertTrue(card.foldPurchases)
        XCTAssertEqual(card.groups[1].links[1].destination?.host(), "www.kobo.com")
        XCTAssertFalse(card.groups[1].links[0].isSure)
        XCTAssertTrue(card.groups[2].links[0].isSure)
        XCTAssertNil(try self.card(#"{"card":null}"#))
    }

    func testOnTheUSAppStoreTheWholeCardShows() throws {
        let card = try XCTUnwrap(card(Self.classic))
        XCTAssertEqual(card.shown(purchaseLinks: true), card)
    }

    func testOutsideTheUSOnlyFreeCopiesShow() throws {
        let classic = try XCTUnwrap(card(Self.classic)?.shown(purchaseLinks: false))
        XCTAssertNotNil(classic.freeEbook)
        XCTAssertEqual(classic.note?.lead, "Free to read.")
        XCTAssertEqual(classic.groups.map(\.key), ["free"])
        XCTAssertEqual(classic.shopCount, 0)
        XCTAssertFalse(classic.foldPurchases)
        XCTAssertEqual(classic.purchaseFootnote, "")

        // Nothing free: no card at all, and nothing said about buying.
        let tor = try XCTUnwrap(card(Self.tor))
        XCTAssertNil(tor.shown(purchaseLinks: false))
        XCTAssertEqual(tor.shown(purchaseLinks: true)?.note?.lead, "Usually works in Book Worms.")
    }

    func testANoteThatDoesntSayWhatItsAboutHidesWithTheShops() throws {
        let json = """
        {"card":{"note":{"tone":"good","lead":null,"text":"Sold without DRM."},"freeEbook":null,
         "groups":[{"key":"free","title":"Free","purchase":false,"note":null,"links":[
           {"id":"librivox","name":"LibriVox","monogram":"LV","detail":"Audiobook","url":"https://librivox.org/253","tag":"free","tagLabel":"Free"}]}],
         "foldPurchases":false,"purchaseFootnote":"x"}}
        """
        let shown = try XCTUnwrap(card(json)?.shown(purchaseLinks: false))
        XCTAssertNil(shown.note)
        XCTAssertEqual(shown.groups.count, 1)
    }

    func testOnlyTheUSStorefrontAllowsShopLinks() {
        XCTAssertTrue(CopyStorefront.allowsPurchaseLinks(countryCode: "USA"))
        for code in ["CAN", "GBR", "DEU", "JPN", "usa", "US", "", nil] as [String?] {
            XCTAssertFalse(CopyStorefront.allowsPurchaseLinks(countryCode: code), code ?? "nil")
        }
    }

    func testFreeEbooksComeOnlyFromTheTwoLibraries() throws {
        func url(_ s: String) -> URL { URL(string: s)! }
        XCTAssertTrue(FreeEbookSource.canDownload(url("https://standardebooks.org/ebooks/jane-austen/pride-and-prejudice/downloads/jane-austen_pride-and-prejudice.epub")))
        XCTAssertTrue(FreeEbookSource.canDownload(url("https://www.gutenberg.org/ebooks/1342.epub3.images")))
        for bad in [
            "http://standardebooks.org/ebooks/a/b/downloads/a_b.epub",
            "https://standardebooks.org.evil.example/a.epub",
            "https://evil.example/standardebooks.org/a.epub",
            "https://user@evil.example/a.epub",
            "https://bookworms.live/a.epub",
            "file:///private/var/a.epub",
        ] {
            XCTAssertFalse(FreeEbookSource.canDownload(url(bad)), bad)
        }
        // Where the answer came from, after a redirect.
        XCTAssertTrue(FreeEbookSource.isTrusted(url("https://www.gutenberg.org/cache/epub/1342/pg1342-images-3.epub")))
        XCTAssertTrue(FreeEbookSource.isTrusted(url("https://aleph.gutenberg.org/cache/epub/1342/pg1342-images-3.epub")))
        XCTAssertFalse(FreeEbookSource.isTrusted(url("https://notgutenberg.org/a.epub")))
        XCTAssertFalse(FreeEbookSource.isTrusted(url("http://www.gutenberg.org/a.epub")))
        XCTAssertFalse(FreeEbookSource.isTrusted(nil))

        XCTAssertTrue(FreeEbookSource.looksLikeEPUB(Data([0x50, 0x4B, 0x03, 0x04])))
        XCTAssertFalse(FreeEbookSource.looksLikeEPUB(Data("<!DO".utf8)))
        XCTAssertFalse(FreeEbookSource.looksLikeEPUB(Data()))
    }

    func testLinksThatArentWebLinksDontOpen() throws {
        let json = """
        {"card":{"note":null,"freeEbook":null,"groups":[{"key":"free","title":"Free","purchase":false,"note":null,"links":[
          {"id":"a","name":"A","monogram":"A","detail":"","url":"javascript:alert(1)","tag":"free","tagLabel":"Free"},
          {"id":"b","name":"B","monogram":"B","detail":"","url":"http://librivox.org/253","tag":"free","tagLabel":"Free"},
          {"id":"c","name":"C","monogram":"C","detail":"","url":"https://librivox.org/253","tag":"free","tagLabel":"Free"}]}],
         "foldPurchases":false,"purchaseFootnote":""}}
        """
        let links = try XCTUnwrap(card(json)).groups[0].links
        XCTAssertNil(links[0].destination)
        XCTAssertNil(links[1].destination)
        XCTAssertNotNil(links[2].destination)
    }
}
