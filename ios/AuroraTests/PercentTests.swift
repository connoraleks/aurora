import XCTest
@testable import Aurora

/// The same numbers `src/domain/percent.test.ts` checks on the website, so the two apps
/// round a percent the same way.
final class PercentTests: XCTestCase {
    private let samples: [(value: Double, whole: Int, reach: Int, amount: Int)] = [
        (0, 0, 0, 0),
        (0.4, 0, 1, 0),
        (0.5, 0, 1, 1),
        (41.2, 41, 42, 41),
        (44.6, 44, 45, 45),
        (99.6, 99, 100, 100),
        (100, 100, 100, 100),
        (120, 100, 100, 120),
        (-3, 0, 0, 0),
    ]

    func testRoundsAPlaceDownAWaitingPlaceUpAndAnAmountToTheNearest() {
        for s in samples {
            XCTAssertEqual(Percent.whole(s.value), s.whole, "place \(s.value)")
            XCTAssertEqual(Percent.reach(s.value), s.reach, "waits at \(s.value)")
            XCTAssertEqual(Percent.amount(s.value), s.amount, "amount \(s.value)")
        }
        XCTAssertEqual(Percent.text(99.6), "99%")
        XCTAssertEqual(Percent.whole(.nan), 0)
        XCTAssertEqual(Percent.whole(.infinity), 0)
    }
}
