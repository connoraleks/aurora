import XCTest
@testable import Aurora

/// The same answers as src/domain/goal-shelf.test.ts.
final class GoalShelfTests: XCTestCase {
    func testPicks() {
        func said(_ lastYear: Int?) -> [String] { GoalShelf.picks(year: 2027, lastYear: lastYear).map { "\($0.books) \($0.says)" } }
        XCTAssertEqual(said(18), ["12 1 a month", "18 like 2026", "24 2 a month", "52 1 a week"])
        XCTAssertEqual(said(3).first, "3 like 2026")
        XCTAssertEqual(said(70).last, "70 like 2026")
        XCTAssertEqual(said(24), ["12 1 a month", "24 like 2026", "52 1 a week"])
        for none in [nil, 0, 1001] { XCTAssertEqual(said(none), ["12 1 a month", "24 2 a month", "52 1 a week"]) }
        XCTAssertEqual([nil, 0, 5, 12, 13, 18, 24, 25, 60, 2000].map(GoalShelf.start), [12, 12, 12, 12, 24, 24, 24, 25, 60, 1000])
    }

    func testHowOften() {
        XCTAssertEqual(GoalShelf.rate(1), "One in the whole year")
        XCTAssertEqual([2, 3, 4, 5, 6, 8].map(GoalShelf.rate), [6, 4, 3, 2, 2, 2].map { "About 1 every \($0) months" })
        XCTAssertEqual([9, 11, 12, 14].map(GoalShelf.rate), Array(repeating: "About 1 a month", count: 4))
        XCTAssertEqual([18, 24, 30, 51].map(GoalShelf.rate), ["About 1.5 a month", "About 2 a month", "About 2.5 a month", "About 4.5 a month"])
        XCTAssertEqual([52, 60, 78, 104, 364].map(GoalShelf.rate), ["About 1 a week", "About 1 a week", "About 1.5 a week", "About 2 a week", "About 7 a week"])
        XCTAssertEqual([365, 1000].map(GoalShelf.rate), ["About 1 a day", "About 2.5 a day"])
    }

    func testAgainstLastYear() {
        XCTAssertEqual(GoalShelf.versus(24, year: 2027, lastYear: 18), "6 more than 2026")
        XCTAssertEqual(GoalShelf.versus(18, year: 2027, lastYear: 18), "Same as 2026")
        XCTAssertEqual(GoalShelf.versus(12, year: 2027, lastYear: 18), "6 fewer than 2026")
        XCTAssertEqual(GoalShelf.versus(24, year: 2027, lastYear: 18, soFar: true), "6 more than 2026 so far")
        XCTAssertNil(GoalShelf.versus(24, year: 2027, lastYear: 0))
        XCTAssertNil(GoalShelf.versus(24, year: 2027, lastYear: nil))
    }

    func testWhatFillsTheNextSpot() {
        func said(finished: Int = 0, percent: Double? = 42.9, startsLater: Bool = false) -> String {
            GoalShelf.next(books: 24, finished: finished, book: percent.map { GoalShelf.Current(title: "Dracula", percent: $0) }, startsLater: startsLater)
        }
        XCTAssertEqual(said(), "Dracula is 42% of the way to the first spot.")
        XCTAssertEqual(said(finished: 3), "Dracula is 42% of the way to the next spot.")
        XCTAssertEqual(said(percent: 0.4), "Finish Dracula to fill the first spot.")
        XCTAssertEqual(said(percent: nil), "Finish a book to fill the first spot.")
        XCTAssertEqual(said(finished: 24), "Goal reached!")
        XCTAssertEqual(said(startsLater: true), "Your goal is set. It starts January 1.")
    }

    func testTheShelf() {
        XCTAssertEqual([1, 24, 30, 31, 60, 61, 90, 1000].map { GoalShelf.layout($0).rows.map(\.count) },
                       [[1], [24], [30], [30, 1], [30, 30], [45, 16], [45, 45], [45, 45]])
        XCTAssertEqual([24, 31, 61].map { GoalShelf.layout($0).perRow }, [24, 30, 45])
        XCTAssertEqual(GoalShelf.layout(24).rows[0].prefix(2), [GoalShelf.Spine(height: 0.66, color: "#f3ac4d"), GoalShelf.Spine(height: 0.758, color: "#d79446")])
        XCTAssertEqual(GoalShelf.spots(books: 4, finished: 1, percent: 42.9), [1, 0.42, 0, 0])
        XCTAssertEqual(GoalShelf.spots(books: 2, finished: 5, percent: nil), [1, 1])
        XCTAssertEqual(GoalShelf.spots(books: 1000, finished: 0, percent: nil).count, 90)
    }
}
