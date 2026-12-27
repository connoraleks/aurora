@testable import ReaderKit
import XCTest

final class ChapterLayoutTests: XCTestCase {
    private let page = CGSize(width: 320, height: 560)

    func testPagesCoverAllTextWithoutOverlap() throws {
        let body = (1 ... 80).map { "<p>Paragraph \($0) " + String(repeating: "lorem ipsum ", count: 12) + "</p>" }.joined()
        let text = typesetter().typeset(try content(body), contentSize: page)
        let layout = ChapterLayout.layout(text, pageSize: page)
        XCTAssertGreaterThan(layout.pageCount, 5)
        var covered = 0
        for p in 0 ..< layout.pageCount {
            let r = layout.range(ofPage: p)
            XCTAssertEqual(r.location, covered)
            XCTAssertGreaterThan(r.length, 0)
            covered += r.length
            XCTAssertEqual(layout.page(containingRendered: r.location), p)
            XCTAssertEqual(layout.page(containingRendered: NSMaxRange(r) - 1), p)
        }
        XCTAssertEqual(covered, text.attributed.length)
    }

    func testForcedBreaksStartNewPagesAndNoBlankPages() throws {
        let text = typesetter().typeset(try content("<h1 style='page-break-before:always'>One</h1><p>a</p><h1 style='page-break-before:always'>Two</h1><p>b</p>"), contentSize: page)
        let layout = ChapterLayout.layout(text, pageSize: page)
        XCTAssertEqual(layout.pageCount, 2)
        XCTAssertTrue(text.attributed.attributedSubstring(from: layout.range(ofPage: 1)).string.hasPrefix("Two"))
    }

    /// A forced break starts a new text storage; `storageStart` says where it sits in the chapter.
    func testStorageStartPlacesEachPagesStorageInTheChapter() throws {
        let text = typesetter().typeset(try content("<h1 style='page-break-before:always'>One</h1><p>a</p><h1 style='page-break-before:always'>Two</h1><p>b</p>"), contentSize: page)
        let layout = ChapterLayout.layout(text, pageSize: page)
        XCTAssertEqual(layout.storageStart(ofPage: 0), 0)
        let start = layout.storageStart(ofPage: 1)
        XCTAssertEqual(start, layout.range(ofPage: 1).location)
        XCTAssertGreaterThan(start, 0)
        let storage = try XCTUnwrap(layout.layoutManager(forPage: 1).textStorage)
        XCTAssertTrue(storage.string.hasPrefix("Two"))
        XCTAssertEqual(start + storage.length, text.attributed.length)
    }

    func testFullPageImageGetsOnePageAndNoTrailingBlank() throws {
        struct Big: ImageProvider { func image(href: String) -> PlatformImage? { solidImage(size: CGSize(width: 1200, height: 1800)) } }
        let text = typesetter(images: Big()).typeset(try content("<div><img src='cover.jpg'/></div>"), contentSize: page)
        let layout = ChapterLayout.layout(text, pageSize: page)
        XCTAssertEqual(layout.pageCount, 1)
        XCTAssertEqual(layout.range(ofPage: 0), NSRange(location: 0, length: 1))
    }

    func testCanonicalOffsetSurvivesAFontChange() throws {
        let c = try content((1 ... 40).map { "<p>Line \($0) " + String(repeating: "word ", count: 30) + "</p>" }.joined())
        let small = ChapterLayout.layout(typesetter().typeset(c, contentSize: page), pageSize: page)
        var big = TextStyle()
        big.sizeScale = 1.6
        let large = ChapterLayout.layout(typesetter(big).typeset(c, contentSize: page), pageSize: page)
        let canonical = small.canonicalStart(ofPage: 2)
        let pageInLarge = large.page(containingCanonical: canonical)
        XCTAssertGreaterThan(pageInLarge, 2) // bigger text, more pages before the same place
        XCTAssertTrue(NSLocationInRange(large.text.offsetMap.rendered(fromCanonical: canonical), large.range(ofPage: pageInLarge)))
    }

    func testEmptyChapterHasOnePage() throws {
        let layout = ChapterLayout.layout(typesetter().typeset(try content(""), contentSize: page), pageSize: page)
        XCTAssertEqual(layout.pageCount, 1)
        XCTAssertEqual(layout.range(ofPage: 0).length, 0)
    }

    /// A line stays on the page when the line itself fits. The space under a paragraph isn't text:
    /// it must not send the paragraph's last line to the next page and leave this one short.
    func testAParagraphsLastLineStaysWhenOnlyTheSpaceUnderItDoesNotFit() throws {
        let body = (1 ... 12).map { "<p>Paragraph \($0) " + String(repeating: "lorem ipsum dolor ", count: 12) + "</p>" }.joined()
        let c = try content(body, css: "p { margin: 1em 0 }")
        var pushed = 0
        for height in stride(from: CGFloat(400), through: 460, by: 4) {
            let size = CGSize(width: 320, height: height)
            let text = typesetter().typeset(c, contentSize: size)
            let layout = ChapterLayout.layout(text, pageSize: size)
            assertEveryPageDraws(layout, length: text.attributed.length)
            for p in 0 ..< layout.pageCount {
                let bottom = layout.layoutManager(forPage: p).usedRect(for: layout.textContainer(forPage: p)).maxY
                XCTAssertLessThanOrEqual(bottom, height, "page \(p) at \(height) runs past its bottom")
                guard p + 1 < layout.pageCount else { continue }
                let next = layout.range(ofPage: p + 1).location
                // The next page opens mid-paragraph: its first line must not have fitted here.
                guard (text.attributed.string as NSString).character(at: next - 1) != 10 else { continue }
                let line = layout.layoutManager(forPage: p + 1).lineFragmentUsedRect(forGlyphAt: layout.layoutManager(forPage: p + 1).glyphIndexForCharacter(at: next), effectiveRange: nil)
                if bottom + line.height <= height { pushed += 1 }
            }
        }
        XCTAssertEqual(pushed, 0, "lines moved to the next page although they fitted")
    }

    /// Between two paragraphs on one page the space is all there.
    func testSpaceBetweenParagraphsOnAPageIsUnchanged() throws {
        let c = try content("<p>One</p><p>Two</p>", css: "p { margin: 20px 0 }")
        let layout = ChapterLayout.layout(typesetter().typeset(c, contentSize: page), pageSize: page)
        let manager = layout.layoutManager(forPage: 0)
        let one = manager.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil)
        let two = manager.lineFragmentUsedRect(forGlyphAt: manager.glyphIndexForCharacter(at: 4), effectiveRange: nil)
        XCTAssertEqual(two.minY - one.maxY, 20, accuracy: 0.5)
    }

    /// A heading isn't squeezed in at the foot of a page, away from the text it opens.
    func testAHeadingIsNotSqueezedInAtTheFootOfAPage() throws {
        let c = try content("<p>One</p><h2>Two</h2><p>Three</p>", css: "p { margin: 0 } h2 { margin: 0 0 40px }")
        let roomy = ChapterLayout.layout(typesetter().typeset(c, contentSize: page), pageSize: page)
        XCTAssertEqual(roomy.pageCount, 1)
        let manager = roomy.layoutManager(forPage: 0)
        let heading = manager.lineFragmentUsedRect(forGlyphAt: manager.glyphIndexForCharacter(at: 4), effectiveRange: nil)
        // Room for the heading and a little of the space under it.
        let size = CGSize(width: page.width, height: heading.maxY + 5)
        let text = typesetter().typeset(c, contentSize: page)
        let layout = ChapterLayout.layout(text, pageSize: size)
        XCTAssertEqual(layout.page(containingRendered: 4), 1)
    }

    /// Every page draws something and the pages draw all of the text.
    private func assertEveryPageDraws(_ layout: ChapterLayout, length: Int, file: StaticString = #filePath, line: UInt = #line) {
        var drawn = 0
        for p in 0 ..< layout.pageCount {
            let manager = layout.layoutManager(forPage: p)
            let glyphs = manager.glyphRange(for: layout.textContainer(forPage: p))
            XCTAssertGreaterThan(glyphs.length, 0, "page \(p) draws nothing", file: file, line: line)
            drawn += manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil).length
        }
        XCTAssertEqual(drawn, length, "some text is never drawn", file: file, line: line)
    }

    func testInlineFigureWithCaptionFitsAtLargeLineSpacing() throws {
        struct Big: ImageProvider { func image(href: String) -> PlatformImage? { solidImage(size: CGSize(width: 2000, height: 3000)) } }
        var style = TextStyle()
        style.mode = .aurora
        style.lineHeight = 1.15 * 1.5
        let c = try content("<p>Before</p><p><img src='map.png'/><br/>Caption</p><p>After the figure.</p>")
        let text = typesetter(style, images: Big()).typeset(c, contentSize: page)
        let layout = ChapterLayout.layout(text, pageSize: page)
        assertEveryPageDraws(layout, length: text.attributed.length)
        // TextKit puts an oversized line on an empty page anyway; it must not be clipped.
        for p in 0 ..< layout.pageCount {
            let used = layout.layoutManager(forPage: p).usedRect(for: layout.textContainer(forPage: p))
            XCTAssertLessThanOrEqual(used.maxY, page.height + 0.5, "page \(p) is clipped")
        }
    }

    func testLineTallerThanThePageStillLetsTheRestOfTheChapterShow() {
        let attributed = NSMutableAttributedString(string: "Huge\n", attributes: [.font: PlatformFont.systemFont(ofSize: 900)])
        attributed.append(NSAttributedString(string: "The rest of the chapter.", attributes: [.font: PlatformFont.systemFont(ofSize: 17)]))
        let text = ChapterText(
            attributed: attributed,
            offsetMap: OffsetMap(pairs: [(rendered: 0, canonical: 0, length: attributed.length)], renderedLength: attributed.length, canonicalLength: attributed.length),
            pageBreaksBefore: [],
            anchors: [:],
            footnotes: [:]
        )
        let layout = ChapterLayout.layout(text, pageSize: page)
        assertEveryPageDraws(layout, length: attributed.length)
    }

    func testChapterOpenerSpaceShowsAtTheTopOfThePage() throws {
        let css = """
        .heading { display: block; margin-bottom: 2em; min-height: 12em; text-align: center }
        .contents { display: block; padding-top: 3em }
        .number-block { display: block; min-height: 1.65em }
        .title { display: block; font-size: 1em; line-height: 1.2; margin: 0 }
        p { margin: 0 }
        """
        let c = try content("<div class='heading'><div class='contents'><div><div class='number-block'></div><div><h1 class='title'>48</h1></div></div></div></div><p>Body</p>", css: css)
        let text = typesetter().typeset(c, contentSize: page)
        let layout = ChapterLayout.layout(text, pageSize: page)
        XCTAssertEqual(layout.pageCount, 1)
        XCTAssertGreaterThanOrEqual(top(of: 0, in: layout), 74.4 - 1)
        let body = (text.attributed.string as NSString).range(of: "Body").location
        XCTAssertGreaterThan(top(of: body, in: layout), 74.4 + 19 + 90)
    }

    func testSpaceAboveASectionAfterAPageBreakIsKept() throws {
        let c = try content("<p>One</p><h2 style='page-break-before: always; margin-top: 60px'>Two</h2>", css: "p { margin: 0 }")
        let text = typesetter().typeset(c, contentSize: page)
        let layout = ChapterLayout.layout(text, pageSize: page)
        XCTAssertEqual(layout.pageCount, 2)
        XCTAssertGreaterThanOrEqual(top(of: layout.range(ofPage: 1).location, in: layout), 59)
        XCTAssertLessThan(top(of: 0, in: layout), 10)
    }

    /// The top of the glyph at rendered offset `offset`, in its page's coordinates.
    private func top(of offset: Int, in layout: ChapterLayout) -> CGFloat {
        let page = layout.page(containingRendered: offset)
        let manager = layout.layoutManager(forPage: page)
        let container = layout.textContainer(forPage: page)
        // Each stretch between forced breaks has its own storage, starting at offset 0.
        let local = manager.characterRange(forGlyphRange: manager.glyphRange(for: container), actualGlyphRange: nil).location
        let storageStart = layout.range(ofPage: page).location - local
        let glyph = manager.glyphIndexForCharacter(at: offset - storageStart)
        return manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).minY
    }
}
