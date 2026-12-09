@testable import ReaderKit
import CoreGraphics
import XCTest

final class SVGRendererTests: XCTestCase {
    /// The divider from Dungeon Crawler Carl: a 3pt grey bar across a 144x64 box.
    private let divider = ##"<svg xmlns="http://www.w3.org/2000/svg" width="144" height="64"><path d="M0 30h144v3H0z" fill="#606060" fill-rule="evenodd"/></svg>"##

    func testSimpleDividerDrawsItsBar() throws {
        let (image, size) = try XCTUnwrap(SVGRenderer.render(Data(divider.utf8), scale: 1))
        XCTAssertEqual(size, CGSize(width: 144, height: 64))
        let bar = try pixel(image, x: 72, y: 31)
        XCTAssertEqual(bar.a, 255)
        XCTAssertEqual(Int(bar.r), 0x60, accuracy: 2)
        XCTAssertEqual(try pixel(image, x: 72, y: 10).a, 0) // above the bar is transparent
        XCTAssertEqual(try pixel(image, x: 72, y: 50).a, 0) // and below it
        XCTAssertNotNil(SVGRenderer.image(from: Data(divider.utf8)))
    }

    func testViewBoxScalesToTheGivenSize() throws {
        let svg = #"<svg viewBox="0 0 10 10" width="100" height="100"><rect x="5" y="0" width="5" height="10" fill="red"/></svg>"#
        let (image, size) = try XCTUnwrap(SVGRenderer.render(Data(svg.utf8), scale: 1))
        XCTAssertEqual(size, CGSize(width: 100, height: 100))
        XCTAssertEqual(try pixel(image, x: 75, y: 50).a, 255)
        XCTAssertEqual(try pixel(image, x: 25, y: 50).a, 0)
    }

    func testPathDataParsesCompactNumbersAndArcs() throws {
        XCTAssertEqual(try XCTUnwrap(SVGRenderer.path("M10 10h20v20H10z")).boundingBoxOfPath, CGRect(x: 10, y: 10, width: 20, height: 20))
        XCTAssertEqual(try XCTUnwrap(SVGRenderer.path("M0,0l5-5.5.5.5")).boundingBoxOfPath.maxX, 5.5, accuracy: 0.001)
        let arc = try XCTUnwrap(SVGRenderer.path("M0 0a5 5 0 0 0 10 0")).boundingBoxOfPath
        XCTAssertEqual(arc.width, 10, accuracy: 0.01)
        XCTAssertEqual(arc.height, 5, accuracy: 0.01)
    }

    func testSVGWithTextIsNotDrawnHalfway() {
        let svg = #"<svg width="10" height="10"><text x="0" y="10">Hi</text></svg>"#
        XCTAssertNil(SVGRenderer.render(Data(svg.utf8), scale: 1))
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let data = try XCTUnwrap(image.dataProvider?.data) as Data
        let offset = y * image.bytesPerRow + x * 4
        return (data[offset], data[offset + 1], data[offset + 2], data[offset + 3])
    }
}
