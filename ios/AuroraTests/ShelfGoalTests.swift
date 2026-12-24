import XCTest
@testable import Aurora

/// The same cases as src/domain/shelf-goals.test.ts.
final class ShelfGoalTests: XCTestCase {
    private let today = "2026-12-24"

    private func line(_ finished: Int, _ total: Int, _ by: String?) -> String {
        ShelfGoal.line(.init(finished: finished, total: total), finishBy: by, today: today)
    }

    private func pace(_ finished: Int, _ total: Int, _ by: String?) -> String? {
        ShelfGoal.pace(.init(finished: finished, total: total), finishBy: by, today: today)
    }

    func testCountsTheShelfsFinishedBooks() {
        let count = ShelfGoal.Count(statuses: ["finished", "reading", "finished", "want_to_read", "did_not_finish"])
        XCTAssertEqual(count, .init(finished: 2, total: 5))
        XCTAssertEqual(line(2, 5, "2027-03-20"), "2 of 5 finished, by March 20")
        XCTAssertEqual(line(2, 5, nil), "2 of 5 finished")
        XCTAssertEqual(line(2, 5, "2026-12-01"), "2 of 5 finished. December 1 has passed.")
        XCTAssertEqual(line(5, 5, "2027-03-20"), "All 5 finished")
        XCTAssertEqual(line(1, 1, nil), "Finished")
        XCTAssertEqual(line(0, 0, nil), "Nothing on this shelf yet")
    }

    func testSaysHowOftenToFinishOne() {
        XCTAssertEqual(pace(2, 5, "2027-03-20"), "One every 4 weeks gets you there")
        XCTAssertEqual(pace(0, 8, "2027-03-20"), "One every 10 days gets you there")
        XCTAssertEqual(pace(0, 3, "2026-12-26"), "One a day gets you there")
        XCTAssertEqual(pace(0, 5, "2026-12-25"), "3 a day gets you there")
        XCTAssertEqual(pace(4, 5, "2027-03-20"), "One to go")
        XCTAssertNil(pace(2, 5, nil))
        XCTAssertNil(pace(2, 5, "2026-12-23"))
        XCTAssertNil(pace(5, 5, "2027-03-20"))
    }

    func testFinishedBooksComeFirst() {
        let books = Array(["want_to_read", "finished", "did_not_finish", "reading", "finished"].enumerated())
        XCTAssertEqual(ShelfGoal.order(books) { $0.element }.map(\.offset), [1, 4, 3, 0, 2])
    }
}
