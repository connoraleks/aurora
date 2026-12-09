@testable import ReaderKit
import XCTest

final class XMLNodeTests: XCTestCase {
    func testParsesElementsTextAndAttributes() throws {
        let root = try XMLDocumentParser.parse(Data("<html xmlns='http://www.w3.org/1999/xhtml'><body class='a b' id='top'><p epub:type='noteref'>Hi <em>there</em></p></body></html>".utf8))
        let body = try XCTUnwrap(root.first { $0.name == "body" })
        XCTAssertEqual(body.classes, ["a", "b"])
        XCTAssertEqual(body.id, "top")
        let p = body.elementChildren[0]
        XCTAssertEqual(p.attribute("epub:type"), "noteref")
        XCTAssertEqual(p.textContent, "Hi there")
        XCTAssertEqual(p.children.map(\.name), ["#text", "em"])
    }

    func testLenientRepairsCommonBreakage() throws {
        let html = "<html><body><p>Fish &amp; chips & mash&nbsp;&mdash;yes<br>next<img src='a.png'></p></body></html>"
        XCTAssertThrowsError(try XMLDocumentParser.parse(Data(html.utf8)))
        let root = try XMLDocumentParser.parseLenient(Data(html.utf8))
        let p = try XCTUnwrap(root.first { $0.name == "p" })
        XCTAssertEqual(p.textContent, "Fish & chips & mash\u{00A0}\u{2014}yesnext")
        XCTAssertEqual(p.children.filter(\.isElement).map(\.name), ["br", "img"])
    }

    func testDoctypeWithEntitiesIsRepaired() throws {
        let html = """
        <?xml version="1.0" encoding="utf-8"?>
        <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">
        <html xmlns="http://www.w3.org/1999/xhtml"><body><p>caf&eacute;</p></body></html>
        """
        let root = try XMLDocumentParser.parseLenient(Data(html.utf8))
        XCTAssertEqual(root.first { $0.name == "p" }?.textContent, "café")
    }

    func testHopelessMarkupThrows() {
        XCTAssertThrowsError(try XMLDocumentParser.parseLenient(Data("<html><body><p>open <b>bold</p></body></html>".utf8)))
    }
}
