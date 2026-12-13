@testable import ReaderKit
import XCTest

final class OPFParserTests: XCTestCase {
    func testParsesMetadataManifestSpineAndCover() throws {
        let opf = """
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub-id">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>Dungeon</dc:title><dc:creator>Matt D.</dc:creator><dc:creator>Second</dc:creator>
            <dc:identifier id="pub-id">urn:isbn:9781234567897</dc:identifier><dc:identifier>other</dc:identifier>
            <dc:language>en</dc:language><meta name="cover" content="cov"/>
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="c1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
            <item id="c2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
            <item id="cov" href="images/cover.jpg" media-type="image/jpeg"/>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
          </manifest>
          <spine toc="ncx"><itemref idref="c1"/><itemref idref="c2" linear="no"/><itemref idref="ghost"/></spine>
          <guide><reference type="Copyright-Page" href="text/ch1.xhtml" title="Copyright"/><reference type="text" href="text/ch2.xhtml#start"/></guide>
        </package>
        """
        let pkg = try OPFParser.parse(Data(opf.utf8), packagePath: "OEBPS/content.opf")
        XCTAssertEqual(pkg.metadata.title, "Dungeon")
        XCTAssertEqual(pkg.metadata.authors, ["Matt D.", "Second"])
        XCTAssertEqual(pkg.uniqueIdentifier, "urn:isbn:9781234567897")
        XCTAssertEqual(pkg.metadata.language, "en")
        XCTAssertEqual(pkg.manifest["c1"]?.href, "OEBPS/text/ch1.xhtml")
        XCTAssertEqual(pkg.spine.map(\.idref), ["c1", "c2", "ghost"])
        XCTAssertEqual(pkg.spine.map(\.linear), [true, false, true])
        XCTAssertEqual(pkg.navPath, "OEBPS/nav.xhtml")
        XCTAssertEqual(pkg.ncxPath, "OEBPS/toc.ncx")
        XCTAssertEqual(pkg.coverImagePath, "OEBPS/images/cover.jpg")
        XCTAssertEqual(pkg.guide, [
            Landmark(type: "copyright-page", href: "OEBPS/text/ch1.xhtml", fragment: nil),
            Landmark(type: "text", href: "OEBPS/text/ch2.xhtml", fragment: "start"),
        ])
    }

    func testContainerPointsAtPackage() throws {
        let xml = "<container xmlns='urn:oasis:names:tc:opendocument:xmlns:container'><rootfiles><rootfile full-path='OEBPS/content.opf' media-type='application/oebps-package+xml'/></rootfiles></container>"
        XCTAssertEqual(try ContainerParser.packagePath(from: Data(xml.utf8)), "OEBPS/content.opf")
    }
}
