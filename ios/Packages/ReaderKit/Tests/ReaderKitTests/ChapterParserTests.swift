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

    func testBeforeAndAfterContentIsShownButNotCanonical() throws {
        let c = try content("<h1 class='title open close'>48</h1><p>Text</p>", css: ".open:before { content: \"[ \" } .close::after { content: ' ]' }")
        XCTAssertEqual(c.canonicalText, "48Text")
        XCTAssertEqual(c.blocks[0].runs.map(\.text), ["[ ", "48", " ]"])
        XCTAssertTrue(c.blocks[0].runs[0].isGenerated)
        XCTAssertEqual(c.blocks[0].canonicalRange, NSRange(location: 0, length: 2))
        XCTAssertEqual(c.title, "48")
    }

    func testContentValuesStringsEscapesQuotesAndAttr() {
        let node = XMLNode(name: "a", attributes: ["title": "T"])
        XCTAssertEqual(StyleResolver.contentText(#""\201C" attr(title) open-quote 'x'"#, node: node), "\u{201C}T\u{201C}x")
        XCTAssertNil(StyleResolver.contentText("none", node: node))
        XCTAssertEqual(StyleResolver.contentText("counter(chapter)", node: node), "")
    }

    func testChapterOpenerSpacingComesFromContainerPaddingAndMinHeight() throws {
        let css = """
        .heading { display: block; margin-bottom: 2em; min-height: 12em; text-align: center }
        .contents { display: block; padding-top: 3em }
        .number-block { display: block; min-height: 1.65em }
        .title { display: block; font-size: 1em; line-height: 1.2; margin: 0 }
        p { margin: 0 }
        """
        let c = try content("<div class='heading'><div class='contents'><div><div class='number-block'></div><div><h1 class='title'>48</h1></div></div></div></div><p>Body</p>", css: css)
        XCTAssertEqual(c.blocks.count, 2)
        XCTAssertEqual(c.blocks[0].style.marginTop, 3 * 16 + 1.65 * 16, accuracy: 0.01) // padding, then the empty box's height
        // min-height 12em less what the heading used (74.4 above plus one 19.2pt line), then the 2em margin.
        XCTAssertEqual(c.blocks[0].style.marginBottom, (192 - 93.6) + 32, accuracy: 0.01)
        XCTAssertEqual(c.blocks[1].style.marginTop, 0)
    }

    func testNestedMarginsCollapseIntoTheFirstBlock() throws {
        let c = try content("<div style='margin-top: 20px; margin-bottom: 30px'><p style='margin: 10px 0'>One</p></div><p style='margin: 5px 0'>Two</p>")
        XCTAssertEqual(c.blocks[0].style.marginTop, 20)
        XCTAssertEqual(c.blocks[0].style.marginBottom, 30)
        XCTAssertEqual(c.blocks[1].style.marginTop, 5)
    }

    func testImagePercentWidthResolvesAgainstInlineBlockAncestors() throws {
        let css = ".block { display: inline-block; width: 11.2em } .size { display: inline-block; width: 28.1% } img { width: 100% }"
        let c = try content("<div><span class='block'><span class='size'><img src='rule.svg'/></span></span></div><p><img src='wide.png' style='width: 50%'/></p>", css: css)
        let ornament = try XCTUnwrap(c.blocks[0].runs.first?.image)
        guard case .px(let width) = ornament.width else { return XCTFail("expected an absolute width, got \(String(describing: ornament.width))") }
        XCTAssertEqual(width, 11.2 * 16 * 0.281, accuracy: 0.01)
        XCTAssertEqual(c.blocks[1].runs.first?.image?.width, .percent(50)) // no sized ancestor: still a share of the column
    }
}
