@testable import ReaderKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
import ZIPFoundation

final class ComicTests: XCTestCase {
    func testPageOrderIsNaturalAndSkipsJunk() {
        let paths = [
            "Saga 01/page10.jpg", "Saga 01/page2.jpg", "Saga 01/page1.JPG",
            "__MACOSX/Saga 01/._page1.jpg", "Saga 01/.DS_Store", "Saga 01/Thumbs.db",
            "ComicInfo.xml", "Saga 01/._page3.jpg", "Saga 01/page3.webp",
        ]
        XCTAssertEqual(ComicPageOrder.pages(from: paths), [
            "Saga 01/page1.JPG", "Saga 01/page2.jpg", "Saga 01/page3.webp", "Saga 01/page10.jpg",
        ])
    }

    func testSniffsByContentNotName() {
        XCTAssertEqual(ComicFormat.sniff(Data([0x50, 0x4B, 0x03, 0x04])), .zip)
        XCTAssertEqual(ComicFormat.sniff(Data("Rar!\u{1A}\u{07}".utf8)), .rar)
        XCTAssertEqual(ComicFormat.sniff(Data("%PDF-1.7".utf8)), .pdf)
        XCTAssertNil(ComicFormat.sniff(Data("hello".utf8)))
    }

    func testParsesComicInfo() throws {
        let xml = """
        <?xml version="1.0"?>
        <ComicInfo xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
          <Title>Chapter One</Title><Series>Saga</Series><Number>12</Number>
          <Year>2013</Year><Writer>Brian K. Vaughan, Fiona Staples</Writer>
          <PageCount>3</PageCount><Manga>YesAndRightToLeft</Manga>
          <Pages><Page Image="0" Type="FrontCover"/><Page Image="1" DoublePage="True"/></Pages>
        </ComicInfo>
        """
        let info = try XCTUnwrap(ComicInfo.parse(Data(xml.utf8)))
        XCTAssertEqual(info.displayTitle, "Saga #12")
        XCTAssertEqual(info.writers, ["Brian K. Vaughan", "Fiona Staples"])
        XCTAssertEqual(info.year, 2013)
        XCTAssertTrue(info.isRightToLeft)
        XCTAssertEqual(info.doublePages, [1])
        XCTAssertNil(ComicInfo.parse(Data("<other/>".utf8)))
    }

    func testSpreadsPairFacingPagesAroundCoverAndWidePages() {
        XCTAssertEqual(ComicLayout.spreads(pageCount: 3, twoUp: false), [[0], [1], [2]])
        XCTAssertEqual(ComicLayout.spreads(pageCount: 6, twoUp: true), [[0], [1, 2], [3, 4], [5]])
        XCTAssertEqual(ComicLayout.spreads(pageCount: 6, twoUp: true, coverAlone: false), [[0, 1], [2, 3], [4, 5]])
        XCTAssertEqual(ComicLayout.spreads(pageCount: 7, twoUp: true, widePages: [3]), [[0], [1, 2], [3], [4, 5], [6]])
        XCTAssertEqual(ComicLayout.spreads(pageCount: 5, twoUp: true, widePages: [2]), [[0], [1], [2], [3, 4]])
        let spreads = ComicLayout.spreads(pageCount: 6, twoUp: true)
        XCTAssertEqual(ComicLayout.spreadIndex(of: 4, in: spreads), 2)
    }

    func testStripStacksPagesAtScreenWidth() {
        // Height over width: a normal page, a long strip, a wide spread.
        let strip = ComicStripLayout(aspects: [1.5, 4, 0.5], width: 400)
        XCTAssertEqual(strip.tops, [0, 600, 2200, 2400])
        XCTAssertEqual(strip.height, 2400)
        XCTAssertEqual(strip.frame(of: 1), CGRect(x: 0, y: 600, width: 400, height: 1600))
        XCTAssertEqual(strip.page(at: -20), 0)
        XCTAssertEqual(strip.page(at: 599), 0)
        XCTAssertEqual(strip.page(at: 600), 1)
        XCTAssertEqual(strip.page(at: 9999), 2)
        XCTAssertEqual(strip.pages(from: 500, to: 700), 0 ..< 2)
        XCTAssertEqual(strip.pages(from: 600, to: 2200), 1 ..< 2)
        XCTAssertEqual(strip.pages(from: -300, to: 5000), 0 ..< 3)
        // An unknown size falls back to a typical page.
        XCTAssertEqual(ComicStripLayout(aspects: [0, .nan], width: 100).tops, [0, 150, 300])
        XCTAssertEqual(ComicStripLayout(aspects: [], width: 100).pages(from: 0, to: 50), 0 ..< 0)
    }

    func testStripKeepsYourPlaceWhenPageSizesChange() {
        let before = ComicStripLayout(aspects: [1.5, 1.5, 1.5], width: 400)
        let place = before.position(at: 900)
        XCTAssertEqual(place.page, 1)
        XCTAssertEqual(place.fraction, 0.5, accuracy: 0.001)
        // Page 0 turns out to be a long strip: the same spot on page 1 is further down.
        let after = ComicStripLayout(aspects: [4, 1.5, 1.5], width: 400)
        XCTAssertEqual(after.offset(page: place.page, fraction: place.fraction), 1900)
    }

    func testStripCurrentPageReachesBothEnds() {
        let strip = ComicStripLayout(aspects: [1.5, 1.5, 0.25], width: 400)
        XCTAssertEqual(strip.currentPage(top: 0, viewportHeight: 800), 0)
        XCTAssertEqual(strip.currentPage(top: 300, viewportHeight: 800), 0)
        XCTAssertEqual(strip.currentPage(top: 450, viewportHeight: 800), 1)
        // A page opened at its top is that page (where the strip is long enough to scroll there).
        let long = ComicStripLayout(aspects: [1.5, 1.5, 1.5], width: 400)
        XCTAssertEqual(long.currentPage(top: 600, viewportHeight: 800), 1)
        // Pulled past the end, it's still the last page.
        XCTAssertEqual(strip.currentPage(top: 600, viewportHeight: 800), 2)
        // The short last page never gets that far up the screen, but the end counts.
        XCTAssertEqual(strip.currentPage(top: 500, viewportHeight: 800), 2)
    }

    func testTellsWebtoonsFromPages() {
        let page = CGSize(width: 1988, height: 3056)
        let slice = CGSize(width: 800, height: 6400)
        XCTAssertFalse(ComicStripLayout.looksLikeWebtoon(sizes: [page, page, page, slice]))
        XCTAssertTrue(ComicStripLayout.looksLikeWebtoon(sizes: [slice, slice, page, slice]))
        XCTAssertFalse(ComicStripLayout.looksLikeWebtoon(sizes: [slice]))
    }

    func testPercentAndPageRoundTrip() {
        XCTAssertEqual(ComicLayout.percent(page: 0, pageCount: 25), 0)
        XCTAssertEqual(ComicLayout.percent(page: 24, pageCount: 25), 100)
        XCTAssertEqual(ComicLayout.page(atPercent: 50, pageCount: 25), 12)
        XCTAssertEqual(ComicLayout.percent(page: 0, pageCount: 1), 100)
        XCTAssertTrue(ComicLayout.prefersTwoUp(viewSize: CGSize(width: 1000, height: 800)))
        XCTAssertFalse(ComicLayout.prefersTwoUp(viewSize: CGSize(width: 400, height: 800)))
    }

    func testOpensCBZAndDecodesDownsampledPages() throws {
        let url = try makeCBZ(pages: [
            ("p2.png", CGSize(width: 300, height: 450)),
            ("p1.png", CGSize(width: 300, height: 450)),
            ("p3.png", CGSize(width: 600, height: 450)),
        ])
        let comic = try ComicDocument.open(url: url)
        XCTAssertEqual(comic.format, .zip)
        XCTAssertEqual(comic.pagePaths, ["p1.png", "p2.png", "p3.png"])
        let image = try XCTUnwrap(comic.image(at: 0, maxPixels: 150))
        XCTAssertEqual(max(image.width, image.height), 150)
        XCTAssertEqual(comic.pageSize(at: 2), CGSize(width: 600, height: 450))
        XCTAssertEqual(comic.widePages(), [2])
        XCTAssertNil(comic.image(at: 3, maxPixels: 100))
    }

    func testFindsPlainMargins() throws {
        // A white page with dark art in the middle 60%.
        let image = try XCTUnwrap(makeImage(size: CGSize(width: 200, height: 300)) { context in
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
            context.setFillColor(CGColor(gray: 0.2, alpha: 1))
            context.fill(CGRect(x: 30, y: 45, width: 140, height: 210))
        })
        let rect = ComicBorders.contentRect(of: image)
        XCTAssertEqual(rect.minX, 0.15, accuracy: 0.03)
        XCTAssertEqual(rect.width, 0.7, accuracy: 0.05)
        XCTAssertEqual(rect.minY, 0.15, accuracy: 0.03)

        // Art to the edges: nothing to trim.
        let full = try XCTUnwrap(makeImage(size: CGSize(width: 100, height: 100)) { context in
            context.setFillColor(CGColor(red: 0.8, green: 0.2, blue: 0.2, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        })
        XCTAssertEqual(ComicBorders.contentRect(of: full), CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    // MARK: - Fixtures

    private func makeImage(size: CGSize, draw: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        draw(context)
        return context.makeImage()
    }

    private func png(_ image: CGImage) -> Data {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private func makeCBZ(pages: [(String, CGSize)]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("comic-\(UUID().uuidString).cbz")
        let archive = try Archive(url: url, accessMode: .create)
        for (name, size) in pages {
            let image = try XCTUnwrap(makeImage(size: size) { context in
                context.setFillColor(CGColor(gray: 0.5, alpha: 1))
                context.fill(CGRect(origin: .zero, size: size))
            })
            let data = png(image)
            try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .none) { position, chunk in
                data.subdata(in: Int(position) ..< Int(position) + chunk)
            }
        }
        return url
    }
}
