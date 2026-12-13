@testable import ReaderKit
import XCTest

final class NavParserTests: XCTestCase {
    func testParsesNestedNav() throws {
        let nav = "<html xmlns='http://www.w3.org/1999/xhtml' xmlns:epub='http://www.idpf.org/2007/ops'><body><nav epub:type='landmarks'><ol><li><a href='x.xhtml'>Skip</a></li></ol></nav><nav epub:type='toc'><ol><li><a href='text/ch1.xhtml'>One</a><ol><li><a href='text/ch1.xhtml#s2'>One point two</a></li></ol></li><li><span></span><ol><li><a href='text/ch2.xhtml'>Two</a></li></ol></li></ol></nav></body></html>"
        let toc = try NavParser.parseNav(Data(nav.utf8), navPath: "OEBPS/nav.xhtml")
        XCTAssertEqual(toc.map(\.title), ["One", "Two"])
        XCTAssertEqual(toc[0].children.first?.fragment, "s2")
        XCTAssertEqual(toc[0].children.first?.href, "OEBPS/text/ch1.xhtml")
    }

    func testParsesNCX() throws {
        let ncx = "<ncx xmlns='http://www.daisy.org/z3986/2005/ncx/'><navMap><navPoint><navLabel><text>One</text></navLabel><content src='text/ch1.xhtml'/><navPoint><navLabel><text>Sub</text></navLabel><content src='text/ch1.xhtml#a'/></navPoint></navPoint></navMap></ncx>"
        let toc = try NavParser.parseNCX(Data(ncx.utf8), ncxPath: "OEBPS/toc.ncx")
        XCTAssertEqual(toc.count, 1)
        XCTAssertEqual(toc[0].href, "OEBPS/text/ch1.xhtml")
        XCTAssertEqual(toc[0].children.map(\.title), ["Sub"])
    }

    func testNavWithoutListIsEmpty() throws {
        XCTAssertEqual(try NavParser.parseNav(Data("<html><body><nav/></body></html>".utf8), navPath: "nav.xhtml"), [])
    }

    func testParsesLandmarks() throws {
        let nav = "<html xmlns='http://www.w3.org/1999/xhtml' xmlns:epub='http://www.idpf.org/2007/ops'><body><nav epub:type='toc'><ol><li><a href='text/ch1.xhtml'>One</a></li></ol></nav><nav epub:type='landmarks'><ol><li><a epub:type='copyright-page' href='text/copy.xhtml'>Copyright</a></li><li><a epub:type='toc' href='nav.xhtml#toc'>Contents</a></li><li><a epub:type='bodymatter' href='text/ch1.xhtml'>Start</a></li><li><a href='x.xhtml'>No type</a></li></ol></nav></body></html>"
        let marks = try NavParser.parseLandmarks(Data(nav.utf8), navPath: "OEBPS/nav.xhtml")
        XCTAssertEqual(marks, [
            Landmark(type: "copyright-page", href: "OEBPS/text/copy.xhtml", fragment: nil),
            Landmark(type: "toc", href: "OEBPS/nav.xhtml", fragment: "toc"),
            Landmark(type: "bodymatter", href: "OEBPS/text/ch1.xhtml", fragment: nil),
        ])
        XCTAssertEqual(try NavParser.parseLandmarks(Data("<html><body><nav epub:type='toc'><ol/></nav></body></html>".utf8), navPath: "nav.xhtml"), [])
    }
}
