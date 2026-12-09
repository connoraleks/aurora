@testable import ReaderKit
import XCTest

final class PositionTests: XCTestCase {
    func testPercentRoundTrips() {
        let bp = BookProgress(chapterLengths: [100, 300, 600])
        XCTAssertEqual(bp.total, 1000)
        XCTAssertEqual(bp.percent(at: Position(index: 1, offset: 150)), 25)
        XCTAssertEqual(bp.percent(at: Position(index: 2, offset: 600)), 100)
        XCTAssertEqual(bp.percent(at: Position(index: 2, offset: 599)), 99.9)
        XCTAssertEqual(bp.position(atPercent: 62), Position(index: 2, offset: 220))
        XCTAssertEqual(bp.position(atPercent: 0), Position(index: 0, offset: 0))
        XCTAssertEqual(bp.position(atPercent: 100), Position(index: 2, offset: 600))
    }

    func testEmptyChaptersAreSkippedWhenMappingPercent() {
        let bp = BookProgress(chapterLengths: [0, 100, 0, 100])
        XCTAssertEqual(bp.position(atPercent: 50), Position(index: 3, offset: 0))
        XCTAssertEqual(bp.position(atPercent: 10), Position(index: 1, offset: 20))
    }

    func testCodecAndMigration() throws {
        let doc = try EPUBDocument.open(url: try FixtureBook.minimal(chapters: [
            ("OEBPS/text/ch1.xhtml", "<html><body><p>a</p></body></html>"),
            ("OEBPS/text/ch2.xhtml", "<html><body><p>b</p></body></html>"),
        ]).write(name: "pos"))
        let p = Position(index: 1, offset: 42, href: "OEBPS/text/ch2.xhtml")
        XCTAssertEqual(PositionCodec.decode(PositionCodec.encode(p), in: doc), p)
        XCTAssertEqual(PositionCodec.encode(p), #"{"href":"OEBPS/text/ch2.xhtml","index":1,"offset":42,"v":2}"#)
        let readium = #"{"href":"/OEBPS/text/ch2.xhtml","type":"application/xhtml+xml","locations":{"progression":0.5,"totalProgression":0.7,"position":12}}"#
        XCTAssertEqual(PositionCodec.migrateReadium(readium, in: doc, chapterLengths: [100, 200]), Position(index: 1, offset: 100, href: "OEBPS/text/ch2.xhtml"))
        XCTAssertNil(PositionCodec.decode(readium, in: doc))
        let relative = #"{"href":"text/ch1.xhtml","locations":{"progression":0.25}}"#
        XCTAssertEqual(PositionCodec.migrateReadium(relative, in: doc, chapterLengths: [100, 200])?.offset, 25)
    }
}
