@testable import ReaderKit
import XCTest

final class StyleResolverTests: XCTestCase {
    func testCascadeOrderAndInheritance() throws {
        let root = try XMLDocumentParser.parse(Data("<html><body><div class='c'><p style='text-indent: 2em'>a <em class='x'>b</em></p></div></body></html>".utf8))
        let sheet = CSSStylesheet.parse("div { color: #112233; font-size: 20px } p { font-size: 1.5em; text-indent: 1em } .x { font-weight: bold } em { font-weight: normal !important; color: red }", basePath: "OEBPS/a.css")
        let r = StyleResolver(stylesheets: [sheet])
        let div = try XCTUnwrap(root.first { $0.name == "div" })
        let p = div.elementChildren[0]
        let em = p.elementChildren[0]
        let divStyle = r.style(for: div, parent: .root)
        let pStyle = r.style(for: p, parent: divStyle)
        let emStyle = r.style(for: em, parent: pStyle)
        XCTAssertEqual(pStyle.fontSize, 30)
        XCTAssertEqual(pStyle.textIndent, 60)
        XCTAssertEqual(pStyle.color, RGBA(hex: 0x112233))
        XCTAssertTrue(emStyle.italic)
        XCTAssertEqual(emStyle.fontWeight, 400)
        XCTAssertEqual(emStyle.color, RGBA(hex: 0xFF0000))
    }

    func testUserAgentDefaultsAndBreaks() throws {
        let root = try XMLDocumentParser.parse(Data("<html><head><title>t</title></head><body><h1 style='page-break-before: always'>H</h1><ul><li>i</li></ul></body></html>".utf8))
        let r = StyleResolver(stylesheets: [])
        let h1 = r.style(for: try XCTUnwrap(root.first { $0.name == "h1" }), parent: .root)
        XCTAssertEqual(h1.fontSize, 32)
        XCTAssertEqual(h1.fontWeight, 700)
        XCTAssertTrue(h1.breakBefore)
        XCTAssertEqual(r.style(for: try XCTUnwrap(root.first { $0.name == "title" }), parent: .root).display, .none)
        let ul = r.style(for: try XCTUnwrap(root.first { $0.name == "ul" }), parent: .root)
        XCTAssertEqual(ul.paddingLeft, 40)
        XCTAssertEqual(r.style(for: try XCTUnwrap(root.first { $0.name == "li" }), parent: ul).display, .listItem)
        XCTAssertEqual(r.style(for: try XCTUnwrap(root.first { $0.name == "li" }), parent: ul).listStyle, .disc)
    }
}
