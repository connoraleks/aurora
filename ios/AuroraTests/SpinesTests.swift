import XCTest
@testable import Aurora

/// The Spines view's rules, checked against what the website works out for the same books
/// (src/domain/spines.ts; numbers from running it).
final class SpinesTests: XCTestCase {
    func testHashMatchesTheWebsite() {
        XCTAssertEqual(Spines.hash("Dune"), 0.24475401715486172, accuracy: 1e-12)
        XCTAssertEqual(Spines.hash("The Hitchhiker’s Guide to the Galaxy"), 0.12501684183371645, accuracy: 1e-12)
        XCTAssertEqual(Spines.hash("Piranesi"), 0.41182782929666056, accuracy: 1e-12)
    }

    func testLayoutsMatchTheWebsite() {
        XCTAssertEqual(Spines.layout(title: "Dune", author: "Frank Herbert", pages: 600, genre: "science-fiction"),
                       Spines.Layout(width: 0.2309, height: 0.8943, style: .tech, lines: ["Dune"], titleSize: 0.0738, author: "Herbert", authorSize: 0.05))
        XCTAssertEqual(Spines.layout(title: "The Hitchhiker’s Guide to the Galaxy", author: "Douglas Adams", pages: 216, genre: "humor"),
                       Spines.Layout(width: 0.11, height: 0.8775, style: .rounded, lines: ["The Hitchhiker's Guide to the Galaxy"], titleSize: 0.04, author: nil, authorSize: 0.043))
        XCTAssertEqual(Spines.layout(title: "The Name of the Wind", author: "Patrick Rothfuss", pages: 662, genre: "fantasy"),
                       Spines.Layout(width: 0.2538, height: 0.9706, style: .engraved, lines: ["The Name of", "the Wind"], titleSize: 0.0523, author: "Rothfuss", authorSize: 0.05))
        XCTAssertEqual(Spines.layout(title: "It", author: "Stephen King", pages: 1184, genre: "horror"),
                       Spines.Layout(width: 0.36, height: 0.8988, style: .condensed, lines: ["It"], titleSize: 0.09, author: "King", authorSize: 0.05))
        XCTAssertEqual(Spines.layout(title: "Piranesi", author: "Susanna Clarke", pages: 272, genre: nil),
                       Spines.Layout(width: 0.1101, height: 0.9177, style: .plain, lines: ["Piranesi"], titleSize: 0.0495, author: nil, authorSize: 0.043))
    }

    func testPagesAndLimits() {
        XCTAssertEqual(Spines.pages(500, 300), 500)
        XCTAssertEqual(Spines.pages(nil, 300), 300)
        XCTAssertEqual(Spines.pages(0, nil), 320)
        XCTAssertEqual(Spines.width(pages: 10), Spines.minWidth)
        XCTAssertEqual(Spines.width(pages: 4000), Spines.maxWidth)
    }

    func testFallbackAndChecking() {
        XCTAssertEqual(Spines.fallback(title: "Piranesi"), Spines.fallback(title: "Piranesi"))
        XCTAssertNil(Spines.checked(.init(base: "red", accent: "#000000", ink: "#ffffff")))
        XCTAssertEqual(Spines.checked(.init(base: "#18285A", accent: "#ebc83c", ink: "#ebc83c"))?.base, "#18285a")
    }

    func testEveryFontIsBundled() {
        for style in Spines.Style.allCases {
            guard let name = Spines.types[style]?.font else { continue }
            XCTAssertNotNil(UIFont(name: name, size: 12), name)
        }
    }
}
