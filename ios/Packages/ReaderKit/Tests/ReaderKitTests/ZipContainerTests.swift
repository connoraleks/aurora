@testable import ReaderKit
import XCTest

final class ZipContainerTests: XCTestCase {
    func testReadsEntriesAndResolvesHrefs() throws {
        let url = try FixtureBook.minimal(chapters: [("OEBPS/ch1.xhtml", "<html><body><p>Hi</p></body></html>")]).write(name: "zip")
        let zip = try ZipContainer(url: url)
        XCTAssertTrue(zip.contains("META-INF/container.xml"))
        XCTAssertEqual(String(data: try zip.data(at: "mimetype"), encoding: .utf8), "application/epub+zip")
        XCTAssertEqual(ZipContainer.resolve(href: "../images/a%20b.png#x", relativeTo: "OEBPS/text/ch1.xhtml"), "OEBPS/images/a b.png")
        XCTAssertEqual(ZipContainer.normalize("./OEBPS//ch1.xhtml"), "OEBPS/ch1.xhtml")
        XCTAssertEqual(ZipContainer.fragment(of: "ch1.xhtml#note-2"), "note-2")
        XCTAssertThrowsError(try zip.data(at: "missing.txt"))
    }

    func testNotAZipThrows() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("not-a-zip-\(UUID().uuidString).epub")
        try Data("hello".utf8).write(to: url)
        XCTAssertThrowsError(try ZipContainer(url: url))
    }
}
