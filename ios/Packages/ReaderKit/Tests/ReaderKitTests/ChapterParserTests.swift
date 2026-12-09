@testable import ReaderKit
import XCTest

final class ChapterParserTests: XCTestCase {
    func testCanonicalTextIsStableAndCountsHiddenText() throws {
        let c = try content("<h1 id='h'>Title</h1>\n  <p>Hello,\n   <b>world</b>!</p><p class='hide'>secret</p><p>A<br/>B<img src='i.png' alt='pic'/></p>", css: ".hide { display: none }")
        XCTAssertEqual(c.canonicalText, "Title Hello, world!secretA\nB\u{FFFC}") // the canonical contract
        XCTAssertEqual(c.blocks.count, 3) // the hidden paragraph is not in the flow
        XCTAssertEqual(c.blocks[1].runs.map(\.text).joined(), "Hello, world!")
        XCTAssertEqual(c.anchors["h"], 0)
        XCTAssertEqual(c.title, "Title")
    }

    func testBlocksRunsAnchorsAndFootnotes() throws {
        let c = try content("<h2 id='h'>Head</h2><p>See<a epub:type='noteref' href='#n1'>1</a> here</p><aside epub:type='footnote' id='n1'><p>Note text</p></aside><ul><li>One</li><li>Two</li></ul><div style='page-break-before: always'><p>New page</p></div>")
        XCTAssertEqual(c.title, "Head")
        XCTAssertEqual(c.blocks.map(\.kind), [.heading(2), .paragraph, .listItem(marker: "•"), .listItem(marker: "•"), .paragraph])
        XCTAssertEqual(c.blocks[1].runs.map(\.text), ["See", "1", " here"])
        XCTAssertTrue(c.blocks[1].runs[1].isNoteRef)
        XCTAssertEqual(c.blocks[1].runs[1].link, "OEBPS/c.xhtml#n1")
        XCTAssertEqual(c.footnotes["n1"]?.blocks.first?.runs.first?.text, "Note text")
        XCTAssertTrue(c.blocks[4].breakBefore)
        XCTAssertEqual(c.anchors["h"], 0)
        XCTAssertEqual(c.blocks[0].canonicalRange, NSRange(location: 0, length: 4))
        XCTAssertEqual(c.blocks[2].style.marginLeft, 40)
    }

    func testCanonicalLengthMatchesFullParse() throws {
        let html = "<html><body><p>ab <i>cd</i></p><p style='display:none'>ef</p><pre>  x\n  y</pre><img src='a.png'/></body></html>"
        let dom = ChapterDOM(resource: EPUBResource(index: 0, href: "x", mediaType: "application/xhtml+xml"), root: try XMLDocumentParser.parse(Data(html.utf8)), stylesheets: [], basePath: "x")
        let full = ChapterParser.parse(dom, resolver: StyleResolver(stylesheets: []), chapterIndex: 0)
        XCTAssertEqual(ChapterParser.canonicalLength(of: dom), full.canonicalLength)
    }

    func testRenderedTextMatchesCanonicalForBookText() throws {
        let c = try content("<p>  One  <em> two </em> three </p><ol start='3'><li>x</li></ol>")
        for block in c.blocks {
            for run in block.runs where !run.isGenerated {
                let canonical = (c.canonicalText as NSString).substring(with: run.canonicalRange)
                XCTAssertEqual(run.text.replacingOccurrences(of: "\u{2028}", with: "\n"), canonical)
            }
        }
        XCTAssertEqual(c.blocks[0].runs.map(\.text).joined(), "One two three")
        XCTAssertEqual(c.blocks[1].kind, .listItem(marker: "3."))
    }

    func testEndnotesStayInTheFlowAndAsideFootnotesLeaveIt() throws {
        let c = try content("<p>Text<a epub:type='noteref' href='#n1'>1</a></p><aside epub:type='footnote' id='n1'><p>Side</p></aside><ol><li epub:type='endnote' id='e1'><p>End text</p></li></ol>")
        let flow = c.blocks.flatMap(\.runs).map(\.text).joined()
        XCTAssertTrue(flow.contains("End text"))
        XCTAssertFalse(flow.contains("Side"))
        XCTAssertNotNil(c.footnotes["n1"])
        XCTAssertNotNil(c.anchors["e1"])
    }
}

