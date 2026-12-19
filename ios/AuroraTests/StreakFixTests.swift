import XCTest
@testable import Aurora

/// Fixing a missed day: the same words and limits as src/domain/streak-fix.ts.
final class StreakFixTests: XCTestCase {
    func testLimitsMatchTheWebsiteAndTheDatabase() {
        XCTAssertEqual(StreakFix.daysBack, 7)
        XCTAssertEqual(StreakFix.perThirtyDays, 4)
    }

    func testSaysTheDaysInWords() {
        XCTAssertEqual(StreakFix.short("2026-12-14"), "Mon 14")
        XCTAssertEqual(StreakFix.long("2026-12-14"), "Monday, December 14")
        XCTAssertEqual(StreakFix.spoken(.init(date: "2026-12-14", state: .missed)), "Monday, December 14: missed. Mark as read")
        XCTAssertEqual(StreakFix.spoken(.init(date: "2026-12-14", state: .fixed)), "Monday, December 14: fixed. Undo")
    }

    func testSaysHowManyFixesAreLeft() {
        XCTAssertTrue(StreakFix.note(left: 1).contains("1 fix left"))
        XCTAssertTrue(StreakFix.note(left: 2).hasPrefix("Read but forgot to log? Mark the day and your streak keeps going."))
        XCTAssertTrue(StreakFix.note(left: 0).contains("No fixes left for now"))
        XCTAssertEqual(StreakFix.errorText("no_fixes_left"), "You can fix up to 4 days in any 30.")
        XCTAssertEqual(StreakFix.errorText("too_old"), "You can fix a day from the past week.")
    }

    func testShowsOnlyWhenADayOfThePastWeekIsNotRead() throws {
        let json = #"{"days":[{"date":"2026-12-12","state":"read"},{"date":"2026-12-13","state":"missed"}],"left":4}"#
        let week = try JSONDecoder().decode(StreakFix.Week.self, from: Data(json.utf8))
        XCTAssertTrue(StreakFix.shows(week, hasActivity: true))
        XCTAssertFalse(StreakFix.shows(week, hasActivity: false))
        XCTAssertFalse(StreakFix.shows(.init(days: [.init(date: "2026-12-12", state: .read)], left: 4), hasActivity: true))
        XCTAssertFalse(StreakFix.shows(nil, hasActivity: true))
    }
}
