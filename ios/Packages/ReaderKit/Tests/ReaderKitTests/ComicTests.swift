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
