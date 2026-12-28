import CoreGraphics
import ImageIO
@testable import ReaderKit
import XCTest
import ZIPFoundation

/// Books that aren't files on this device: the same book as from its file, and only the parts of
/// it that are asked for.
final class ByteSourceTests: XCTestCase {
    /// Counts what is read of it.
    private final class Counted: ByteSource, @unchecked Sendable {
        private let data: Data
        private let lock = NSLock()
        private var reads: [Range<Int64>] = []
        var fails = false

        init(_ data: Data) { self.data = data }
        var size: Int64 { Int64(data.count) }
        var asked: Int { lock.withLock { reads.reduce(0) { $0 + $1.count } } }

        func read(_ range: Range<Int64>) throws -> Data {
            if fails { throw URLError(.networkConnectionLost) }
            lock.withLock { reads.append(range) }
            return try DataSource(data).read(range)
        }
    }

    private func zip(_ entries: [(String, Data, CompressionMethod)]) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: url) }
        let archive = try Archive(url: url, accessMode: .create)
        for (path, data, method) in entries {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: method) { data.subdata(in: Int($0) ..< Int($0) + $1) }
        }
        return try Data(contentsOf: url)
    }

    private func noise(_ count: Int) -> Data { Data((0 ..< count).map { UInt8(truncatingIfNeeded: ($0 &* 7919) ^ ($0 >> 5)) }) }

    func testReadsStoredAndPackedEntriesOneAtATime() throws {
        let words = Data(String(repeating: "the lantern keeper ", count: 4000).utf8), page = noise(300_000)
        let source = Counted(try zip([("a/words.txt", words, .deflate), ("a/page é.jpg", page, .none), ("empty.txt", Data(), .none)]))
        let found = try ZipContainer(source: source)
        XCTAssertEqual(found.paths.count, 3)
        let before = source.asked
        XCTAssertEqual(try found.data(at: "a/words.txt"), words)
        XCTAssertLessThan(source.asked - before, 20_000)
        XCTAssertEqual(try found.data(at: "a/page%20é.jpg"), page)
        XCTAssertEqual(try found.data(at: "empty.txt"), Data())
        XCTAssertEqual(found.start(of: "a/page é.jpg"), page.prefix(32 << 10))
        XCTAssertEqual(found.start(of: "a/words.txt"), words.prefix(32 << 10))
        XCTAssertThrowsError(try found.data(at: "missing.txt"))
    }

    func testABrokenZipIsRefused() throws {
        XCTAssertThrowsError(try ZipContainer(source: DataSource(Data("hello".utf8))))
        XCTAssertThrowsError(try ZipContainer(source: DataSource(Data())))
        let whole = try zip([("a.txt", noise(5000), .none)])
        // Cut off, or with its list pointing past the end.
        XCTAssertThrowsError(try ZipContainer(source: DataSource(whole.prefix(whole.count - 30))))
        var wrong = whole
        wrong.replaceSubrange(whole.count - 6 ..< whole.count - 2, with: [0xF0, 0xFF, 0xFF, 0x7F])
        XCTAssertThrowsError(try ZipContainer(source: DataSource(wrong)))
    }

    func testAnEPUBIsTheSameBookAsItsFile() throws {
        let url = try FixtureBook.minimal(chapters: [("OEBPS/ch1.xhtml", "<html><body><p>Hi</p></body></html>")]).write(name: "source")
        let file = try EPUBDocument.open(url: url), source = try EPUBDocument.open(source: DataSource(Data(contentsOf: url)))
        XCTAssertEqual(source.bookKey, file.bookKey)
        XCTAssertEqual(source.metadata.title, file.metadata.title)
        XCTAssertEqual(source.readingOrder.map(\.href), file.readingOrder.map(\.href))
    }

    func testAComicsPagesComeOneByOne() throws {
        func page(_ width: Int, _ height: Int) throws -> Data {
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.7, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let data = NSMutableData()
            let target = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(target, try XCTUnwrap(context.makeImage()), nil)
            XCTAssertTrue(CGImageDestinationFinalize(target))
            return data as Data
        }
        // Something big between the pages, which nobody asked for.
        let source = Counted(try zip([("1.png", page(60, 90), .none), ("2.png", page(120, 80), .deflate), ("notes.bin", noise(400_000), .none)]))
        let comic = try ComicDocument.open(source: source)
        XCTAssertTrue(comic.isRemote)
        XCTAssertEqual(comic.pageCount, 2)
        XCTAssertEqual(comic.pageSize(at: 1), CGSize(width: 120, height: 80))
        XCTAssertEqual(comic.image(at: 0, maxPixels: 90)?.height, 90)
        XCTAssertLessThan(source.asked, 100_000)
        // The connection goes: no page, and no crash.
        source.fails = true
        XCTAssertNil(comic.image(at: 1, maxPixels: 90))
    }

    func testAPDFIsReadInPieces() throws {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 200, height: 300)
        let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        for _ in 0 ..< 3 {
            context.beginPDFPage(nil)
            context.fill(CGRect(x: 20, y: 20, width: 50, height: 50))
            context.endPDFPage()
        }
        context.closePDF()
        let comic = try ComicDocument.open(source: Counted(data as Data))
        XCTAssertEqual(comic.format, .pdf)
        XCTAssertEqual(comic.pageCount, 3)
        XCTAssertEqual(comic.image(at: 2, maxPixels: 300)?.height, 300)
    }
}
