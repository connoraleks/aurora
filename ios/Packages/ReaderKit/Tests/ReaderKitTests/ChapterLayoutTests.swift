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
}
