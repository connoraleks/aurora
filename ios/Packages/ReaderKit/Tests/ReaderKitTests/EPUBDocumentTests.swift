@testable import ReaderKit
import XCTest

final class EPUBDocumentTests: XCTestCase {
    func testOpensFixtureAndExposesStructure() throws {
        let book = FixtureBook.minimal(
            chapters: [
                ("OEBPS/ch1.xhtml", "<html><head><link rel='stylesheet' href='style.css'/></head><body><h1 id='c1'>One</h1><p>Text</p></body></html>"),
                ("OEBPS/ch2.xhtml", "<html><body><p>Two</p></body></html>"),
            ],
            extra: ["OEBPS/style.css": "p { text-indent: 1em }"]
        )
        let doc = try EPUBDocument.open(url: try book.write(name: "doc"))
        XCTAssertEqual(doc.metadata.title, "Fixture")
        XCTAssertEqual(doc.metadata.authors, ["Test Author"])
        XCTAssertEqual(doc.readingOrder.map(\.href), ["OEBPS/ch1.xhtml", "OEBPS/ch2.xhtml"])
        XCTAssertEqual(doc.tableOfContents.map(\.title), ["Chapter 1", "Chapter 2"])
        XCTAssertEqual(doc.bookKey, "urn:uuid:fixture-1")
        let chapter = try doc.chapter(at: 0)
        XCTAssertEqual(chapter.styleTexts, ["p { text-indent: 1em }"])
        XCTAssertEqual(chapter.stylesheets.first?.rules.count, 1)
        XCTAssertEqual(doc.index(ofHref: "OEBPS/ch2.xhtml"), 1)
    }

    func testMalformedChapterThrowsOnlyForThatChapter() throws {
        let book = FixtureBook.minimal(chapters: [
            ("OEBPS/ch1.xhtml", "<html><body><p>open <b>bold</p></body></html>"),
            ("OEBPS/ch2.xhtml", "<html><body><p>Fine</p></body></html>"),
        ])
        let doc = try EPUBDocument.open(url: try book.write(name: "bad"))
        XCTAssertThrowsError(try doc.chapter(at: 0)) { error in
            guard case EPUBError.malformedChapter(let href, _) = error else { return XCTFail("wrong error \(error)") }
            XCTAssertEqual(href, "OEBPS/ch1.xhtml")
        }
        XCTAssertNoThrow(try doc.chapter(at: 1))
    }

    func testSpineItemMissingFromManifestIsSkipped() throws {
        var book = FixtureBook.minimal(chapters: [("OEBPS/ch1.xhtml", "<html><body><p>x</p></body></html>")])
        book.files["OEBPS/content.opf"] = book.files["OEBPS/content.opf"]!.replacingOccurrences(of: "</spine>", with: "<itemref idref=\"ghost\"/></spine>")
        book.files["OEBPS/nav.xhtml"] = "<html><body><p>no nav here</p></body></html>"
        let doc = try EPUBDocument.open(url: try book.write(name: "ghost"))
        XCTAssertEqual(doc.readingOrder.count, 1)
        XCTAssertEqual(doc.tableOfContents, [])
    }

    func testBookKeyFallsBackToFileHash() throws {
        var book = FixtureBook.minimal(chapters: [("OEBPS/ch1.xhtml", "<html><body><p>x</p></body></html>")])
        book.files["OEBPS/content.opf"] = book.files["OEBPS/content.opf"]!.replacingOccurrences(of: "urn:uuid:fixture-1", with: "")
        XCTAssertTrue(try EPUBDocument.open(url: try book.write(name: "nokey")).bookKey.hasPrefix("sha256:"))
    }

    func testProtectedBookIsRefused() throws {
        var book = FixtureBook.minimal(chapters: [("OEBPS/ch1.xhtml", "<html><body><p>x</p></body></html>")])
        book.files["META-INF/encryption.xml"] = "<encryption xmlns='urn:oasis:names:tc:opendocument:xmlns:container' xmlns:enc='http://www.w3.org/2001/04/xmlenc#'><enc:EncryptedData><enc:EncryptionMethod Algorithm='http://www.w3.org/2001/04/xmlenc#aes128-cbc'/><enc:CipherData><enc:CipherReference URI='OEBPS/ch1.xhtml'/></enc:CipherData></enc:EncryptedData></encryption>"
        XCTAssertThrowsError(try EPUBDocument.open(url: try book.write(name: "drm"))) { XCTAssertEqual($0 as? EPUBError, .protected) }
    }
}
