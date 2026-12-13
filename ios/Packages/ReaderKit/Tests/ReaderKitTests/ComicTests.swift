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

    // MARK: - Panels

    /// A page of filled panels on a plain background. Rects are in a 600x900 page, origin top left.
    private func page(panels: [CGRect], background: CGFloat = 1, fill: CGFloat = 0.45) throws -> CGImage {
        let width = 600, height = 900
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: background, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(gray: fill, alpha: 1)
        // CoreGraphics draws from the bottom left.
        for panel in panels {
            context.fill(CGRect(x: panel.minX, y: CGFloat(height) - panel.maxY, width: panel.width, height: panel.height))
        }
        return try XCTUnwrap(context.makeImage())
    }

    private func assertPanel(_ found: CGRect, near expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let unit = CGRect(x: expected.minX / 600, y: expected.minY / 900, width: expected.width / 600, height: expected.height / 900)
        XCTAssertEqual(found.minX, unit.minX, accuracy: 0.02, file: file, line: line)
        XCTAssertEqual(found.minY, unit.minY, accuracy: 0.02, file: file, line: line)
        XCTAssertEqual(found.width, unit.width, accuracy: 0.03, file: file, line: line)
        XCTAssertEqual(found.height, unit.height, accuracy: 0.03, file: file, line: line)
    }

    func testFindsPanelsInReadingOrder() throws {
        // A wide panel on top, two below, and a tall one beside two stacked at the bottom.
        let wide = CGRect(x: 30, y: 30, width: 540, height: 250)
        let left = CGRect(x: 30, y: 300, width: 260, height: 250)
        let right = CGRect(x: 310, y: 300, width: 260, height: 250)
        let tall = CGRect(x: 30, y: 570, width: 260, height: 300)
        let upper = CGRect(x: 310, y: 570, width: 260, height: 140)
        let lower = CGRect(x: 310, y: 730, width: 260, height: 140)
        let image = try page(panels: [lower, right, wide, tall, upper, left])

        let found = ComicPanels.detect(in: image)
        XCTAssertEqual(found.count, 6)
        for (panel, expected) in zip(found, [wide, left, right, tall, upper, lower]) {
            assertPanel(panel, near: expected)
        }

        // Manga: along each row from the right.
        let manga = ComicPanels.detect(in: image, rightToLeft: true)
        XCTAssertEqual(manga.count, 6)
        for (panel, expected) in zip(manga, [wide, right, left, upper, lower, tall]) {
            assertPanel(panel, near: expected)
        }
    }

    func testFindsPanelsOnBlackGutters() throws {
        let top = CGRect(x: 20, y: 20, width: 560, height: 420)
        let bottom = CGRect(x: 20, y: 460, width: 560, height: 420)
        let found = ComicPanels.detect(in: try page(panels: [top, bottom], background: 0, fill: 0.7))
        XCTAssertEqual(found.count, 2)
        assertPanel(found[0], near: top)
        assertPanel(found[1], near: bottom)
    }

    func testPagesWithoutGuttersHaveNoPanels() throws {
        // A splash page: one piece of art.
        XCTAssertEqual(ComicPanels.detect(in: try page(panels: [CGRect(x: 30, y: 30, width: 540, height: 840)])), [])
        // Full-bleed art: the edge isn't a gutter colour at all.
        XCTAssertEqual(ComicPanels.detect(in: try page(panels: [], background: 0.5)), [])
        // A blank page.
        XCTAssertEqual(ComicPanels.detect(in: try page(panels: [])), [])
    }

    func testFindsPanelsAcrossThinGutters() throws {
        // Scans often have gutters well under 1% of the page's height: 6 of 900 here.
        let top = CGRect(x: 20, y: 20, width: 560, height: 280)
        let middle = CGRect(x: 20, y: 306, width: 560, height: 280)
        let bottom = CGRect(x: 20, y: 592, width: 560, height: 288)
        let found = ComicPanels.detect(in: try page(panels: [top, middle, bottom]))
        XCTAssertEqual(found.count, 3)
    }

    func testCreditsPagesAreNotPanels() throws {
        // Decorative strips down the sides and a logo: most of the page is in no box.
        let left = CGRect(x: 30, y: 30, width: 80, height: 840)
        let right = CGRect(x: 490, y: 30, width: 80, height: 840)
        let logo = CGRect(x: 270, y: 150, width: 60, height: 60)
        XCTAssertEqual(ComicPanels.detect(in: try page(panels: [left, right, logo])), [])
    }

    func testIgnoresPageNumbersAndSpecks() throws {
        let top = CGRect(x: 30, y: 30, width: 540, height: 400)
        let bottom = CGRect(x: 30, y: 450, width: 540, height: 390)
        let pageNumber = CGRect(x: 290, y: 870, width: 20, height: 12)
        let found = ComicPanels.detect(in: try page(panels: [top, bottom, pageNumber]))
        XCTAssertEqual(found.count, 2)
    }

    /// A look at what panel detection makes of a real comic. Run with
    /// `COMIC_PANELS_FILE=/path/to/comic.cbz COMIC_PANELS_OUT=/tmp/panels swift test --filter testDrawsPanelsOnARealComic`
    /// to write each page with its panels outlined and numbered in reading order.
    func testDrawsPanelsOnARealComic() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["COMIC_PANELS_FILE"], let out = environment["COMIC_PANELS_OUT"] else {
            throw XCTSkip("Set COMIC_PANELS_FILE and COMIC_PANELS_OUT to try panel detection on a comic.")
        }
        let document = try ComicDocument.open(url: URL(fileURLWithPath: path))
        let folder = URL(fileURLWithPath: out, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let rightToLeft = environment["COMIC_PANELS_RTL"] == "1"
        var withPanels = 0
        var counts: [Int] = []
        let pages = min(document.pageCount, Int(environment["COMIC_PANELS_LIMIT"] ?? "") ?? 40)
        for index in 0 ..< pages {
            guard let image = document.image(at: index, maxPixels: 1400) else { continue }
            let panels = ComicPanels.detect(in: image, rightToLeft: rightToLeft)
            counts.append(panels.count)
            if !panels.isEmpty { withPanels += 1 }
            let width = image.width, height = image.height
            let context = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            for (number, panel) in panels.enumerated() {
                let rect = CGRect(
                    x: panel.minX * CGFloat(width), y: (1 - panel.maxY) * CGFloat(height),
                    width: panel.width * CGFloat(width), height: panel.height * CGFloat(height)
                )
                context.setStrokeColor(red: 1, green: 0.15, blue: 0.3, alpha: 1)
                context.setLineWidth(6)
                context.stroke(rect.insetBy(dx: 3, dy: 3))
                // The reading order, as that many dots in the panel's top left corner.
                context.setFillColor(red: 1, green: 0.15, blue: 0.3, alpha: 1)
                for dot in 0 ... number {
                    context.fillEllipse(in: CGRect(x: rect.minX + 14 + CGFloat(dot) * 26, y: rect.maxY - 36, width: 20, height: 20))
                }
            }
            let file = folder.appendingPathComponent(String(format: "page-%03d-panels-%d.jpg", index + 1, panels.count))
            let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
        }
        print("PANELS \(path): \(withPanels) of \(pages) pages had panels; counts per page: \(counts)")
    }
}
