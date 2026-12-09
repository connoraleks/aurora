@testable import ReaderKit
import XCTest

final class TypesetterTests: XCTestCase {
    private let page = CGSize(width: 300, height: 500)

    func testNoticeChapterShowsMessageWithNoCanonicalText() {
        let c = ChapterContent.notice("This chapter couldn't be displayed.", index: 3, href: "OEBPS/bad.xhtml")
        XCTAssertEqual(c.canonicalLength, 0)
        let text = typesetter().typeset(c, contentSize: page)
        XCTAssertEqual(text.attributed.string, "This chapter couldn't be displayed.")
        XCTAssertEqual(text.offsetMap.canonical(fromRendered: 10), 0)
        XCTAssertEqual(ChapterLayout.layout(text, pageSize: page).pageCount, 1)
    }

    func testPublisherModeKeepsItalicSizeAndOffsets() throws {
        let c = try content("<p>Plain <em>slanted</em> end</p><h1 style='page-break-before:always'>Big</h1>")
        let text = typesetter().typeset(c, contentSize: page)
        XCTAssertEqual(text.attributed.string, "Plain slanted end\nBig")
        let emFont = try XCTUnwrap(text.attributed.attribute(.font, at: 6, effectiveRange: nil) as? PlatformFont)
        XCTAssertTrue(isItalic(emFont))
        let h1Font = try XCTUnwrap(text.attributed.attribute(.font, at: 18, effectiveRange: nil) as? PlatformFont)
        XCTAssertEqual(h1Font.pointSize, 32, accuracy: 0.01)
        XCTAssertEqual(text.pageBreaksBefore, [18])
        XCTAssertEqual(text.offsetMap.canonical(fromRendered: 6), c.blocks[0].runs[1].canonicalRange.location)
        XCTAssertEqual(text.offsetMap.rendered(fromCanonical: c.blocks[1].canonicalRange.location), 18)
    }

    func testAuroraModeOverridesPublisherTypography() throws {
        let c = try content("<p style='font-size: 40px; text-align: justify; font-family: Papyrus'>Hi <b>bold</b></p>")
        var style = TextStyle()
        style.mode = .aurora
        style.baseSize = 20
        let text = typesetter(style, theme: .night).typeset(c, contentSize: page)
        let f = try XCTUnwrap(text.attributed.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont)
        XCTAssertEqual(f.pointSize, 20, accuracy: 0.01)
        XCTAssertTrue(isBold(try XCTUnwrap(text.attributed.attribute(.font, at: 3, effectiveRange: nil) as? PlatformFont)))
        XCTAssertEqual((text.attributed.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.alignment, .natural)
        XCTAssertEqual(text.attributed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? PlatformColor, ReaderTheme.night.text.platformColor)
    }

    func testImagesAreSizedToThePage() throws {
        struct Big: ImageProvider { func image(href: String) -> PlatformImage? { solidImage(size: CGSize(width: 2000, height: 3000)) } }
        let c = try content("<div><img src='big.png'/></div><p>after</p>")
        let text = typesetter(images: Big()).typeset(c, contentSize: page)
        let attachment = try XCTUnwrap(text.attributed.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertEqual(attachment.bounds.height, 450, accuracy: 0.5) // a full-page figure fills 90% of the page height
        XCTAssertLessThanOrEqual(attachment.bounds.width, 300)
        XCTAssertEqual(text.pageBreaksBefore, [2]) // "after" starts a new page after the figure
    }

    func testNearBlackPublisherColourFollowsTheTheme() throws {
        let c = try content("<p style='color: #000'>dark</p><p style='color: #c00000'>red</p>")
        let text = typesetter(theme: .night).typeset(c, contentSize: page)
        XCTAssertEqual(text.attributed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? PlatformColor, ReaderTheme.night.text.platformColor)
        XCTAssertNotEqual(text.attributed.attribute(.foregroundColor, at: 5, effectiveRange: nil) as? PlatformColor, ReaderTheme.night.text.platformColor)
    }

    func testSmallImageAfterAPageBreakIsNotAFullPageFigure() throws {
        struct Small: ImageProvider { func image(href: String) -> PlatformImage? { solidImage(size: CGSize(width: 40, height: 40)) } }
        let c = try content("<p>Before</p><div style='page-break-before:always'><img src='ornament.png'/></div><p>After</p>")
        let text = typesetter(images: Small()).typeset(c, contentSize: page)
        XCTAssertEqual(text.pageBreaksBefore.count, 1) // only the requested break, none after the ornament
        let attachment = try XCTUnwrap(text.attributed.attribute(.attachment, at: text.pageBreaksBefore[0], effectiveRange: nil) as? NSTextAttachment)
        XCTAssertEqual(attachment.bounds.height, 40, accuracy: 0.5)
    }

    func testImageThatCannotLoadShowsNothing() throws {
        let c = try content("<p>Before</p><div><img src='missing.svg'/></div><p>After</p>")
        let text = typesetter().typeset(c, contentSize: page)
        XCTAssertEqual(text.attributed.string, "Before\n\nAfter")
        var attachments = 0
        text.attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.attributed.length)) { value, _, _ in
            if value != nil { attachments += 1 }
        }
        XCTAssertEqual(attachments, 0)
        XCTAssertEqual(text.offsetMap.rendered(fromCanonical: c.blocks[2].canonicalRange.location), 8)
    }

    func testOrnamentKeepsItsMarginsAndSmallSizeInPublisherMode() throws {
        struct Rule: ImageProvider { func image(href: String) -> PlatformImage? { solidImage(size: CGSize(width: 144, height: 64)) } }
        let css = "p { margin: 0 } .break { margin: 1.4em 0; text-align: center } .block { display: inline-block; width: 11.2em } .size { display: inline-block; width: 28.1% } img { width: 100% }"
        let c = try content("<p>Before</p><div class='break'><span class='block'><span class='size'><img src='rule.svg'/></span></span></div><p>After</p>", css: css)
        let text = typesetter(images: Rule()).typeset(c, contentSize: page)
        let at = (text.attributed.string as NSString).range(of: "\u{FFFC}").location
        let attachment = try XCTUnwrap(text.attributed.attribute(.attachment, at: at, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertEqual(attachment.bounds.width, 50, accuracy: 1)
        XCTAssertEqual(attachment.bounds.height, 22, accuracy: 1)
        let paragraph = try XCTUnwrap(text.attributed.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(paragraph.paragraphSpacingBefore, 22.4, accuracy: 0.01)
        XCTAssertEqual(paragraph.paragraphSpacing, 22.4, accuracy: 0.01)
    }

    func testSmallCapsAreFakedWhenTheFontHasNone() throws {
        let c = try content("<p style='font-family: Courier'><span style='font-variant: small-caps'>Time to</span> go</p>")
        let text = typesetter().typeset(c, contentSize: page)
        let capital = try XCTUnwrap(text.attributed.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont)
        if FontRegistry.supportsSmallCaps(capital) { throw XCTSkip("\(capital.fontName) has real small caps") }
        XCTAssertEqual(text.attributed.string, "TIME TO go")
        let small = try XCTUnwrap(text.attributed.attribute(.font, at: 1, effectiveRange: nil) as? PlatformFont)
        XCTAssertEqual(small.pointSize, capital.pointSize * 0.7, accuracy: 0.01)
        let after = try XCTUnwrap(text.attributed.attribute(.font, at: 8, effectiveRange: nil) as? PlatformFont)
        XCTAssertEqual(after.pointSize, capital.pointSize, accuracy: 0.01) // "go" isn't small caps
        XCTAssertEqual(text.offsetMap.canonical(fromRendered: 5), 5)
    }

    func testSyntheticSmallCapsKeepUTF16Lengths() {
        let font = PlatformFont.systemFont(ofSize: 20)
        let result = Typesetter.syntheticSmallCaps("Straße ﬁn", attributes: [.font: font], font: font)
        XCTAssertEqual(result.length, ("Straße ﬁn" as NSString).length)
        XCTAssertTrue(result.string.hasPrefix("STRA"))
    }
}
