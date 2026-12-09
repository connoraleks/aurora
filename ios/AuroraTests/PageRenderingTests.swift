import XCTest
import UIKit
@testable import Aurora
@testable import ReaderKit

/// Pages draw straight from their text container (no UITextView), so a page turn doesn't make
/// the chapter's layout manager redo its layout.
@MainActor
final class PageRenderingTests: XCTestCase {
    private let pageSize = CGSize(width: 300, height: 400)

    private struct RedImages: ImageProvider {
        func image(href: String) -> PlatformImage? {
            UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
                UIColor.red.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
            }
        }
    }

    private func makeLayout(_ body: String) throws -> ChapterLayout {
        let html = "<html xmlns:epub='http://www.idpf.org/2007/ops'><head><title>T</title></head><body>\(body)</body></html>"
        let dom = ChapterDOM(
            resource: EPUBResource(index: 0, href: "OEBPS/c.xhtml", mediaType: "application/xhtml+xml"),
            root: try XMLDocumentParser.parse(Data(html.utf8)),
            stylesheets: [],
            basePath: "OEBPS/c.xhtml"
        )
        let content = ChapterParser.parse(dom, resolver: StyleResolver(stylesheets: []), chapterIndex: 0)
        let typesetter = Typesetter(style: TextStyle(), theme: .paper, fonts: FontRegistry(document: nil), images: RedImages())
        return ChapterLayout.layout(typesetter.typeset(content, contentSize: pageSize), pageSize: pageSize)
    }

    private func makePage(_ layout: ChapterLayout) -> PageViewController {
        let page = PageViewController(layout: layout, ref: PageRef(chapter: 0, page: 0), theme: .paper, footer: "", insets: .zero)
        page.prepare(size: pageSize)
        return page
    }

    /// Pixels in the page drawing matching a test.
    private func count(in page: PageViewController, _ matches: (_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Bool) throws -> Int {
        let view = try XCTUnwrap(page.pageView)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(view.bounds)
            view.layer.render(in: context.cgContext)
        }
        let cg = try XCTUnwrap(image.cgImage)
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let bitmap = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        var total = 0
        for i in stride(from: 0, to: pixels.count, by: 4) where matches(pixels[i], pixels[i + 1], pixels[i + 2]) { total += 1 }
        return total
    }

    func testDrawsTextAndImages() throws {
        let page = makePage(try makeLayout("<p>Some words on the page.</p><p><img src='a.png' alt=''/></p>"))
        XCTAssertGreaterThan(try count(in: page) { r, g, b in r < 100 && g < 100 && b < 100 }, 20, "no dark text pixels")
        XCTAssertGreaterThan(try count(in: page) { r, g, b in r > 200 && g < 60 && b < 60 }, 200, "the image wasn't drawn")
    }

    func testShowingAPageLeavesTheChapterLayoutAlone() throws {
        let words = Array(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit.", count: 40).joined(separator: " ")
        let layout = try makeLayout("<p>\(words)</p><p>\(words)</p>")
        XCTAssertGreaterThan(layout.pageCount, 1)
        let manager = layout.layoutManager(forPage: 0)
        let container = layout.textContainer(forPage: 0)
        let storageLength = try XCTUnwrap(manager.textStorage).length
        XCTAssertEqual(manager.firstUnlaidCharacterIndex(), storageLength)
        let rangeBefore = layout.range(ofPage: 1)
        _ = makePage(layout)
        XCTAssertEqual(container.size, pageSize)
        XCTAssertEqual(manager.firstUnlaidCharacterIndex(), storageLength, "showing a page invalidated the chapter's layout")
        XCTAssertEqual(layout.range(ofPage: 1), rangeBefore)
    }

    func testFindsLinksUnderATap() throws {
        let layout = try makeLayout("<p>Before <a href='notes.xhtml#n1'>the link text</a> after.</p>")
        let page = makePage(layout)
        let manager = layout.layoutManager(forPage: 0)
        let container = layout.textContainer(forPage: 0)
        let storage = try XCTUnwrap(manager.textStorage)
        let linkRange = (storage.string as NSString).range(of: "link")
        let glyphs = manager.glyphRange(forCharacterRange: linkRange, actualCharacterRange: nil)
        let box = manager.boundingRect(forGlyphRange: glyphs, in: container)
        let pageView = try XCTUnwrap(page.pageView)
        let onLink = pageView.convert(CGPoint(x: box.midX, y: box.midY), to: page.view)
        XCTAssertNotNil(page.link(at: onLink))
        XCTAssertTrue(page.link(at: onLink)?.contains("n1") ?? false)

        let plainRange = (storage.string as NSString).range(of: "Before")
        let plainBox = manager.boundingRect(forGlyphRange: manager.glyphRange(forCharacterRange: plainRange, actualCharacterRange: nil), in: container)
        XCTAssertNil(page.link(at: pageView.convert(CGPoint(x: plainBox.midX, y: plainBox.midY), to: page.view)))
    }
}
