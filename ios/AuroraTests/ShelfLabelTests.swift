import SwiftUI
import XCTest
@testable import Aurora

/// The same cases as src/domain/shelf-label.test.ts.
final class ShelfLabelTests: XCTestCase {
    private func label(author: String? = "Pierce Brown", status: String = "finished", percent: Double = 100, rating: Int? = nil, note: BookNote = BookNote()) -> ShelfLabel {
        .book(title: "Red Rising", author: author, status: status, percent: percent, rating: rating, note: note)
    }

    func testStarsOrTheAuthorUntilThereAreSome() {
        XCTAssertEqual(label(rating: 9), ShelfLabel(title: "Red Rising", second: .stars(9)))
        XCTAssertEqual(label().second, .text("Pierce Brown"))
        XCTAssertEqual(label(status: "want_to_read", percent: 0).second, .text("Pierce Brown"))
        XCTAssertEqual(label(author: nil).second, .text(""))
    }

    func testHowFarYouAreInABookYoureReading() {
        XCTAssertEqual(label(status: "reading", percent: 42.6, rating: 8).second, .progress(42.6))
    }

    func testNumbersASeriesAndDatesAStack() {
        let noted = label(note: BookNote(number: 2, year: "2025"))
        XCTAssertEqual(noted.number, "#2")
        XCTAssertEqual(noted.end, "2025")
        XCTAssertEqual(label(note: BookNote(number: 1.5)).number, "#1.5")
        XCTAssertEqual(ShelfLabel.stack("Dune", count: 3, years: "2024–26"), ShelfLabel(title: "Dune", second: .text("3 books"), end: "2024–26"))
        XCTAssertEqual(ShelfLabel.stack("Dune", count: 1).second, .text("1 book"))
        XCTAssertEqual(ShelfLabel.missing("Golden Son", position: 2), ShelfLabel(number: "#2", title: "Golden Son", second: .text("Not in your library")))
    }

    func testANoteAsOneLine() {
        XCTAssertEqual(BookNote(number: 2, year: "2025").text, "#2 · 2025")
        XCTAssertEqual(BookNote(year: "2025").text, "2025")
        XCTAssertNil(BookNote().text)
    }

    func testNoKeepsakeWithoutWords() {
        XCTAssertEqual(ShelfLabel.keepsake(.tome), ShelfLabel(title: "Tome", second: .text("Doorstopper")))
        for keepsake in Keepsake.allCases { XCTAssertNotEqual(ShelfLabel.keepsake(keepsake).second, .text(""), keepsake.rawValue) }
    }

    @MainActor
    func testTheBoardGrowsWithTheTextUpToALimit() {
        XCTAssertEqual(ShelfFace(style: .plain, edge: .labels, typeSize: .large), nil)
        let heights = [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility5].map { ShelfFace(style: .oak, edge: .labels, typeSize: $0)!.height }
        XCTAssertEqual(heights[0], ShelfFace.above + 32 + ShelfFace.below)
        XCTAssertLessThan(heights[0], heights[1])
        XCTAssertLessThan(heights[1], heights[2])
        XCTAssertEqual(heights[2], heights[3])
    }

    /// A thin board holds no words, so it's as slim at every text size, and its rows stand apart.
    @MainActor
    func testAThinBoardStaysSlim() {
        XCTAssertEqual(ShelfFace(style: .plain, edge: .thin, typeSize: .large), nil)
        let blur = ShelfBackPaint(ShelfLook(shelf: .oak, back: .blur), on: nil)
        for typeSize in [DynamicTypeSize.large, .accessibility5] {
            let thin = ShelfFace(style: .oak, edge: .thin, typeSize: typeSize)!, labels = ShelfFace(style: .oak, edge: .labels, typeSize: typeSize)!
            XCTAssertEqual(thin.height, ShelfLook.boardHeight)
            for back in [nil, blur] { XCTAssertGreaterThan(thin.rowSpacing(back: back), labels.rowSpacing(back: back)) }
        }
    }

    /// The stars under a stack on a thin shelf. The same cases as shelf-label.test.ts.
    func testAStacksStarsAreItsAverage() {
        XCTAssertEqual(ShelfLabel.stackRating([9, 8]), 9)
        XCTAssertEqual(ShelfLabel.stackRating([10, nil, 7]), 9)
        XCTAssertEqual(ShelfLabel.stackRating([6, 7, 6]), 6)
        XCTAssertNil(ShelfLabel.stackRating([nil, nil]))
        XCTAssertNil(ShelfLabel.stackRating([]))
    }

    /// A label wider than its cover widens the whole tile, which then stands on a board of its own.
    @MainActor
    func testALabelIsNeverWiderThanItsCover() {
        for typeSize in [DynamicTypeSize.large, .accessibility1, .accessibility5] {
            let face = ShelfFace(style: .walnut, edge: .labels, typeSize: typeSize)!
            let labels = [label(rating: 10), label(rating: 10, note: BookNote(number: 12, year: "2025")), label(), label(status: "reading", percent: 57)]
            for label in labels {
                let host = UIHostingController(rootView: ShelfEdgeLabel(label: label, face: face).dynamicTypeSize(typeSize))
                let size = host.sizeThatFits(in: CGSize(width: 96, height: 1000))
                XCTAssertLessThanOrEqual(size.width, 96, "\(label) at \(typeSize)")
                XCTAssertEqual(size.height, face.height, accuracy: 0.5)
            }
        }
    }
}
