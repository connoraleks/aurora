import XCTest
@testable import Aurora

final class FreshnessTests: XCTestCase {
    func testLoadsWhenItNeverHas() {
        XCTAssertTrue(Freshness.needsReload(lastLoaded: nil))
    }

    func testSkipsMomentsAfterTheLastLoadAndReloadsAfterTheGap() {
        let last = Date(timeIntervalSince1970: 50_000)
        XCTAssertFalse(Freshness.needsReload(lastLoaded: last, now: last.addingTimeInterval(1)))
        XCTAssertFalse(Freshness.needsReload(lastLoaded: last, now: last.addingTimeInterval(9.9)))
        XCTAssertTrue(Freshness.needsReload(lastLoaded: last, now: last.addingTimeInterval(10)))
        XCTAssertTrue(Freshness.needsReload(lastLoaded: last, now: last.addingTimeInterval(3600)))
    }

    func testMatchesTheWebsiteGap() {
        // src/domain/freshness.ts SOCIAL_RELOAD_GAP_MS
        XCTAssertEqual(Freshness.socialGap, 10)
    }

    func testReloadsWhenACountRisesNotWhenItsRead() {
        XCTAssertTrue(Freshness.countRose(from: 0, to: 1))
        XCTAssertTrue(Freshness.countRose(from: 2, to: 3))
        XCTAssertFalse(Freshness.countRose(from: 3, to: 0))
        XCTAssertFalse(Freshness.countRose(from: 1, to: 1))
        XCTAssertFalse(Freshness.countRose(from: nil, to: 4))
        XCTAssertFalse(Freshness.countRose(from: 4, to: nil))
    }

    func testYourProfileReloadsWhenYourLibraryChangesNotWhenThePageArrives() {
        // nil is "not known to be your page yet": the first load, which is already fresh.
        XCTAssertFalse(Freshness.markChanged(from: nil, to: 7))
        XCTAssertFalse(Freshness.markChanged(from: 7, to: nil))
        XCTAssertFalse(Freshness.markChanged(from: nil, to: nil))
        XCTAssertFalse(Freshness.markChanged(from: 7, to: 7))
        XCTAssertTrue(Freshness.markChanged(from: 7, to: 8))
    }
}
