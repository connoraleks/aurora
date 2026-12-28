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

    // Exactly what GET /api/v1/books/:id/copies sends for a public-domain classic that Apple
    // Books has, and for a Tor book it doesn't.
    private static let classic = """
    {"card":{"note":{"tone":"good","lead":"Free to read.","text":"This book is in the public domain in the US.","purchase":false},"freeEbook":{"source":"gutenberg","name":"Project Gutenberg","pageUrl":"https://www.gutenberg.org/ebooks/1342","catalogUrl":"https://www.gutenberg.org/ebooks/1342.opds"},"groups":[{"key":"free","title":"Also free","purchase":false,"note":null,"links":[{"id":"standard_ebooks","name":"Standard Ebooks","monogram":"SE","detail":"Ebook · nicer edition","url":"https://standardebooks.org/ebooks/jane-austen/pride-and-prejudice","tag":"free","tagLabel":"Free","tagTone":"good","allowedEverywhere":false},{"id":"librivox","name":"LibriVox","monogram":"LV","detail":"Audiobook · read by volunteers","url":"https://librivox.org/253","tag":"free","tagLabel":"Free","tagTone":"good","allowedEverywhere":false}]},{"key":"ebook","title":"Ebook","purchase":true,"note":null,"links":[{"id":"bookshop","name":"Bookshop.org","monogram":"B","detail":"Supports local bookshops","url":"https://bookshop.org/search?keywords=Pride%20and%20Prejudice%20Jane%20Austen","tag":"check","tagLabel":"Check store","tagTone":"warn","allowedEverywhere":false},{"id":"kobo","name":"Kobo","monogram":"K","detail":"Biggest catalog","url":"https://www.kobo.com/search?query=Pride%20and%20Prejudice%20Jane%20Austen","tag":"check","tagLabel":"Check store","tagTone":"warn","allowedEverywhere":false},{"id":"ebooks_com","name":"eBooks.com","monogram":"e","detail":"Labels DRM‑free clearly","url":"https://www.ebooks.com/en-us/searchapp/searchresults.net?term=Pride%20and%20Prejudice%20Jane%20Austen","tag":"check","tagLabel":"Check store","tagTone":"warn","allowedEverywhere":false}]},{"key":"audiobook","title":"Audiobook","purchase":true,"note":null,"links":[{"id":"libro_fm","name":"Libro.fm","monogram":"L","detail":"Every audiobook is DRM‑free","url":"https://libro.fm/search?q=Pride%20and%20Prejudice%20Jane%20Austen","tag":"drm_free","tagLabel":"DRM-free","tagTone":"good","allowedEverywhere":false}]},{"key":"apps","title":"Popular stores","purchase":true,"note":{"tone":"plain","lead":null,"purchase":true,"text":"These stores lock books to their own apps, so they won't open in Book Worms. Read or listen there and log your progress here."},"links":[{"id":"kindle","name":"Kindle","monogram":"Ki","detail":"Read in the Kindle app","url":"https://www.amazon.com/s?k=Pride%20and%20Prejudice%20Jane%20Austen&i=digital-text","tag":"locked","tagLabel":"Has DRM","tagTone":"plain","allowedEverywhere":false},{"id":"audible","name":"Audible","monogram":"Au","detail":"Listen in the Audible app","url":"https://www.audible.com/search?keywords=Pride%20and%20Prejudice%20Jane%20Austen","tag":"locked","tagLabel":"Has DRM","tagTone":"plain","allowedEverywhere":false},{"id":"apple_books","name":"Apple Books","monogram":"AB","detail":"Read in Apple Books","url":"https://books.apple.com/us/book/id395545366","tag":"locked","tagLabel":"Has DRM","tagTone":"plain","allowedEverywhere":true}]}],"foldPurchases":true,"purchaseFootnote":"Bought a DRM‑free ebook? Download the file on your iPhone and choose Open in Book Worms. Book Worms doesn't sell books; you buy from the store."}}
    """

    private static let tor = """
    {"card":{"note":{"tone":"good","lead":"Usually works in Book Worms.","purchase":true,"text":"Tor sells its ebooks without DRM. Check the store page says DRM-free before you buy."},"freeEbook":null,"groups":[{"key":"ebook","title":"Ebook","purchase":true,"note":null,"links":[{"id":"bookshop","name":"Bookshop.org","monogram":"B","detail":"Supports local bookshops","url":"https://bookshop.org/search?keywords=The%20Way%20of%20Kings%20Brandon%20Sanderson","tag":"usually_drm_free","tagLabel":"Usually DRM-free","tagTone":"good","allowedEverywhere":false},{"id":"kobo","name":"Kobo","monogram":"K","detail":"Download the EPUB after buying","url":"https://www.kobo.com/search?query=The%20Way%20of%20Kings%20Brandon%20Sanderson","tag":"usually_drm_free","tagLabel":"Usually DRM-free","tagTone":"good","allowedEverywhere":false},{"id":"ebooks_com","name":"eBooks.com","monogram":"e","detail":"Labels DRM‑free clearly","url":"https://www.ebooks.com/en-us/searchapp/searchresults.net?term=The%20Way%20of%20Kings%20Brandon%20Sanderson","tag":"usually_drm_free","tagLabel":"Usually DRM-free","tagTone":"good","allowedEverywhere":false}]},{"key":"audiobook","title":"Audiobook","purchase":true,"note":null,"links":[{"id":"libro_fm","name":"Libro.fm","monogram":"L","detail":"Every audiobook is DRM‑free","url":"https://libro.fm/search?q=The%20Way%20of%20Kings%20Brandon%20Sanderson","tag":"drm_free","tagLabel":"DRM-free","tagTone":"good","allowedEverywhere":false}]},{"key":"apps","title":"Popular stores","purchase":true,"note":{"tone":"plain","lead":null,"purchase":true,"text":"These stores lock books to their own apps, so they won't open in Book Worms. Read or listen there and log your progress here."},"links":[{"id":"kindle","name":"Kindle","monogram":"Ki","detail":"Read in the Kindle app","url":"https://www.amazon.com/s?k=The%20Way%20of%20Kings%20Brandon%20Sanderson&i=digital-text","tag":"locked","tagLabel":"Has DRM","tagTone":"plain","allowedEverywhere":false},{"id":"audible","name":"Audible","monogram":"Au","detail":"Listen in the Audible app","url":"https://www.audible.com/search?keywords=The%20Way%20of%20Kings%20Brandon%20Sanderson","tag":"locked","tagLabel":"Has DRM","tagTone":"plain","allowedEverywhere":false}]}],"foldPurchases":false,"purchaseFootnote":"Bought a DRM‑free ebook? Download the file on your iPhone and choose Open in Book Worms. Book Worms doesn't sell books; you buy from the store."}}
    """

    func testReadsTheWebsitesCard() throws {
        let card = try XCTUnwrap(card(Self.classic))
        XCTAssertEqual(card.note?.lead, "Free to read.")
        XCTAssertEqual(card.note?.look, .good)
        XCTAssertEqual(card.freeEbook?.name, "Project Gutenberg")
        XCTAssertEqual(card.freeEbook?.catalogUrl, "https://www.gutenberg.org/ebooks/1342.opds")
        XCTAssertEqual(card.groups.map(\.key), ["free", "ebook", "audiobook", "apps"])
        XCTAssertEqual(card.freeGroups.map(\.key), ["free"])
        XCTAssertEqual(card.shops.map(\.key), ["ebook", "audiobook", "apps"])
        XCTAssertEqual(card.shopCount, 7)
        XCTAssertTrue(card.foldPurchases)
        XCTAssertEqual(card.groups[1].links[1].destination?.host(), "www.kobo.com")
        XCTAssertEqual(card.groups[0].links[0].look, .good)
        XCTAssertEqual(card.groups[1].links[0].look, .warn)
        XCTAssertEqual(card.groups[2].links[0].look, .good)
        XCTAssertNil(try self.card(#"{"card":null}"#))
    }

    func testTheBigStoresAreMarkedAsLockedToTheirApps() throws {
        let apps = try XCTUnwrap(card(Self.classic)).groups[3]
        XCTAssertEqual(apps.title, "Popular stores")
        XCTAssertEqual(apps.note?.look, .plain)
        XCTAssertEqual(apps.links.map(\.id), ["kindle", "audible", "apple_books"])
        XCTAssertTrue(apps.links.allSatisfy { $0.tagLabel == "Has DRM" && $0.look == .plain })
        XCTAssertEqual(apps.links.map(\.showsEverywhere), [false, false, true])
        XCTAssertEqual(apps.links[2].destination?.absoluteString, "https://books.apple.com/us/book/id395545366")
    }

    func testOnTheUSAppStoreTheWholeCardShows() throws {
        let card = try XCTUnwrap(card(Self.classic))
        XCTAssertEqual(card.shown(purchaseLinks: true), card)
    }

    func testOutsideTheUSFreeCopiesAndApplesOwnStoreShow() throws {
        let classic = try XCTUnwrap(card(Self.classic)?.shown(purchaseLinks: false))
        XCTAssertNotNil(classic.freeEbook)
        XCTAssertEqual(classic.note?.lead, "Free to read.")
        XCTAssertEqual(classic.groups.map(\.key), ["free", "apps"])
        // Apple Books alone, no longer a "shop" to fold away, and without the note on buying.
        let apps = classic.groups[1]
        XCTAssertEqual(apps.links.map(\.id), ["apple_books"])
        XCTAssertFalse(apps.purchase)
        XCTAssertNil(apps.note)
        XCTAssertEqual(classic.shopCount, 0)
        XCTAssertFalse(classic.foldPurchases)
        XCTAssertEqual(classic.purchaseFootnote, "")

        // Nothing free and not on Apple Books: no card at all, and nothing said about buying.
        let tor = try XCTUnwrap(card(Self.tor))
        XCTAssertNil(tor.shown(purchaseLinks: false))
        XCTAssertEqual(tor.shown(purchaseLinks: true)?.note?.lead, "Usually works in Book Worms.")
    }

    func testWhatAnOlderOrNewerServerLeavesOutIsReadCautiously() throws {
        // No "purchase" on the note, no tone or "allowedEverywhere" on the links, a tone this
        // build has never heard of.
        let json = """
        {"card":{"note":{"tone":"sparkly","lead":null,"text":"Sold without DRM."},"freeEbook":null,
         "groups":[{"key":"free","title":"Free","purchase":false,"note":null,"links":[
           {"id":"librivox","name":"LibriVox","monogram":"LV","detail":"Audiobook","url":"https://librivox.org/253","tag":"free","tagLabel":"Free"}]},
          {"key":"apps","title":"Popular stores","purchase":true,"note":null,"links":[
           {"id":"kindle","name":"Kindle","monogram":"Ki","detail":"","url":"https://www.amazon.com/s?k=x","tag":"locked","tagLabel":"Has DRM"}]}],
         "foldPurchases":false,"purchaseFootnote":"x"}}
        """
        let card = try XCTUnwrap(card(json))
        XCTAssertEqual(card.note?.look, .plain)
        XCTAssertEqual(card.groups[0].links[0].look, .plain)
        XCTAssertFalse(card.groups[1].links[0].showsEverywhere)
        let shown = try XCTUnwrap(card.shown(purchaseLinks: false))
        XCTAssertNil(shown.note)
        XCTAssertEqual(shown.groups.map(\.key), ["free"])
    }

    /// Borrowing with a library card isn't buying, so it shows on every App Store, next to
    /// the shops on the US one and without them elsewhere.
    func testLibraryAppsShowOnEveryAppStore() throws {
        let json = """
        {"card":{"note":null,"freeEbook":null,"groups":[
          {"key":"library","title":"Borrow from your library","purchase":false,
           "note":{"tone":"plain","lead":null,"text":"Read or listen in the library's app and log your progress here.","purchase":false},
           "links":[{"id":"libby","name":"Libby","monogram":"Li","detail":"Ebooks and audiobooks","url":"https://libbyapp.com/","tag":"library","tagLabel":"Library card","tagTone":"plain","allowedEverywhere":false}]},
          {"key":"ebook","title":"Ebook","purchase":true,"note":null,"links":[
           {"id":"kobo","name":"Kobo","monogram":"K","detail":"","url":"https://www.kobo.com/search?query=x","tag":"check","tagLabel":"Check store","tagTone":"warn","allowedEverywhere":false}]}],
         "foldPurchases":false,"purchaseFootnote":"x"}}
        """
        let card = try XCTUnwrap(card(json))
        XCTAssertEqual(card.freeGroups.map(\.isLibrary), [true])
        XCTAssertEqual(card.shopCount, 1)
        let abroad = try XCTUnwrap(card.shown(purchaseLinks: false))
        XCTAssertEqual(abroad.groups.map(\.key), ["library"])
        XCTAssertNotNil(abroad.groups[0].note)
        XCTAssertEqual(abroad.groups[0].links[0].look, .plain)
        XCTAssertEqual(UsageStats.storeNames.filter { ["libby", "hoopla"].contains($0) }, ["libby", "hoopla"])
    }

    /// A book whose file is already on the phone (read in the app, say) still gets the card,
    /// for buying a copy to keep or to give: without the download, with the stores unfolded.
    func testWithTheFileOnThePhoneTheStoresStayAndTheDownloadGoes() throws {
        let classic = try XCTUnwrap(card(Self.classic)?.withoutFreeEbook())
        XCTAssertNil(classic.freeEbook)
        XCTAssertFalse(classic.foldPurchases)
        XCTAssertEqual(classic.groups.map(\.key), ["free", "ebook", "audiobook", "apps"])
        XCTAssertEqual(classic.shopCount, 7)
        let tor = try XCTUnwrap(card(Self.tor))
        XCTAssertEqual(tor.withoutFreeEbook(), tor)
        // Outside the US with only the download to offer, nothing is left to show.
        let ebook = try XCTUnwrap(card(Self.classic)?.freeEbook)
        let onlyDownload = GetACopy(note: nil, freeEbook: ebook, groups: [], foldPurchases: true, purchaseFootnote: "")
        XCTAssertNil(onlyDownload.withoutFreeEbook())
    }

    func testOnlyTheUSStorefrontAllowsShopLinks() {
        XCTAssertTrue(CopyStorefront.allowsPurchaseLinks(countryCode: "USA"))
        for code in ["CAN", "GBR", "DEU", "JPN", "usa", "US", "", nil] as [String?] {
            XCTAssertFalse(CopyStorefront.allowsPurchaseLinks(countryCode: code), code ?? "nil")
        }
    }

    func testFreeEbooksComeOnlyFromProjectGutenberg() throws {
        func url(_ s: String) -> URL { URL(string: s)! }
        XCTAssertTrue(FreeEbookSource.canDownload(url("https://www.gutenberg.org/ebooks/1342.opds")))
        for bad in [
            // Standard Ebooks answers a direct link to a file with its donation page.
            "https://standardebooks.org/ebooks/a/b/downloads/a_b.epub",
            "http://www.gutenberg.org/ebooks/1342.opds",
            "https://www.gutenberg.org.evil.example/a.epub",
            "https://evil.example/www.gutenberg.org/a.epub",
            "https://user@evil.example/a.epub",
            "https://bookworms.live/a.epub",
            "file:///private/var/a.epub",
        ] {
            XCTAssertFalse(FreeEbookSource.canDownload(url(bad)), bad)
        }
        // Where the answer came from, after a redirect.
        XCTAssertTrue(FreeEbookSource.isTrusted(url("https://www.gutenberg.org/cache/epub/84/pg84-images-3.epub")))
        XCTAssertTrue(FreeEbookSource.isTrusted(url("https://gutenberg.org/a.epub")))
        XCTAssertFalse(FreeEbookSource.isTrusted(url("https://notgutenberg.org/a.epub")))
        XCTAssertFalse(FreeEbookSource.isTrusted(url("http://www.gutenberg.org/a.epub")))
        XCTAssertFalse(FreeEbookSource.isTrusted(nil))

        XCTAssertTrue(FreeEbookSource.looksLikeEPUB(Data([0x50, 0x4B, 0x03, 0x04])))
        XCTAssertFalse(FreeEbookSource.looksLikeEPUB(Data("<!DO".utf8)))
        XCTAssertFalse(FreeEbookSource.looksLikeEPUB(Data()))
    }

    /// The links of https://www.gutenberg.org/ebooks/84.opds, read on 2026-12-28: one entry
    /// without pictures, then one with them.
    func testTheCatalogEntrySaysWhereTheEbookIs() throws {
        func feed(_ links: String) -> Data {
            Data(#"""
            <?xml version="1.0" encoding="utf-8"?>
            <feed xmlns="http://www.w3.org/2005/Atom" xmlns:opds="http://opds-spec.org/2010/catalog">
            <link type="text/html" rel="alternate" title="HTML Page" href="/ebooks/84"/>
            <entry><title>Frankenstein</title>\#(links)</entry></feed>
            """#.utf8)
        }
        func link(_ type: String, _ href: String, rel: String = "http://opds-spec.org/acquisition") -> String {
            "<link type=\"\(type)\" rel=\"\(rel)\" title=\"EPUB\" length=\"1\" href=\"\(href)\"/>"
        }
        let entry = URL(string: "https://www.gutenberg.org/ebooks/84.opds")!
        let site = "https://www.gutenberg.org/ebooks/84"
        let plain = link("application/epub+zip", "\(site).epub.noimages")
        let kindle = link("application/x-mobipocket-ebook", "\(site).kf8.images")
        let older = link("application/epub+zip", "\(site).epub.images")
        let epub3 = link("application/epub+zip", "\(site).epub3.images")
        func found(_ links: String...) -> String? { FreeEbookSource.epub(inCatalog: feed(links.joined()), at: entry)?.absoluteString }

        XCTAssertEqual(found(plain, kindle, older, epub3), "\(site).epub3.images")
        XCTAssertEqual(found(plain, older, kindle), "\(site).epub.images")
        XCTAssertEqual(found(plain), "\(site).epub.noimages")
        XCTAssertEqual(found(link("application/epub+zip", "/ebooks/84.epub3.images")), "\(site).epub3.images")
        // A recording has no ebook; a file somewhere else isn't fetched; a web page isn't a catalog.
        XCTAssertNil(found(kindle))
        XCTAssertNil(found(link("application/epub+zip", "\(site).epub3.images", rel: "related")))
        XCTAssertNil(found(link("application/epub+zip", "https://evil.example/84.epub3.images")))
        XCTAssertNil(FreeEbookSource.epub(inCatalog: Data("<!DOCTYPE html><html><body>Not found<br></body></html>".utf8), at: entry))
        XCTAssertNil(FreeEbookSource.epub(inCatalog: Data(), at: entry))
    }

    func testSaysWhoIsAsking() {
        XCTAssertEqual(FreeEbookSource.userAgent(version: "1.4.0"), "BookWorms/1.4.0 (+https://bookworms.live; support@bookworms.live)")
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
