import XCTest
@testable import Aurora

final class ReviewPromptTests: XCTestCase {
    private let day = 86_400.0

    func testWaitsForTheFirstDays() {
        let now = Date()
        XCTAssertFalse(ReviewPrompt.shouldAsk(firstSeen: now.addingTimeInterval(-1 * day), askedVersion: nil, version: "1.1.0", now: now))
        XCTAssertTrue(ReviewPrompt.shouldAsk(firstSeen: now.addingTimeInterval(-3 * day), askedVersion: nil, version: "1.1.0", now: now))
    }

    func testAsksOncePerVersion() {
        let now = Date()
        let old = now.addingTimeInterval(-30 * day)
        XCTAssertFalse(ReviewPrompt.shouldAsk(firstSeen: old, askedVersion: "1.1.0", version: "1.1.0", now: now))
        XCTAssertTrue(ReviewPrompt.shouldAsk(firstSeen: old, askedVersion: "1.0.0", version: "1.1.0", now: now))
    }

    func testNeverAsksWithoutAFirstSeenDateOrVersion() {
        let now = Date()
        XCTAssertFalse(ReviewPrompt.shouldAsk(firstSeen: nil, askedVersion: nil, version: "1.1.0", now: now))
        XCTAssertFalse(ReviewPrompt.shouldAsk(firstSeen: now.addingTimeInterval(-30 * day), askedVersion: nil, version: "", now: now))
    }
}
