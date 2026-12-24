import XCTest
@testable import Aurora

/// The same cases as src/domain/pace-goal.test.ts.
final class PaceGoalTests: XCTestCase {
    private let today = "2026-12-24"
    private let goal = PaceGoal(unit: .pages, from: 18, target: 22, endsOn: "2027-01-31")

    func testNamesTheWeeks() {
        XCTAssertEqual(PaceGoal.Week(endsOn: "2026-12-03", pages: 15, minutes: 0).label(today: today), "Dec 3")
        XCTAssertEqual(PaceGoal.Week(endsOn: today, pages: 21, minutes: 20).label(today: today), "Now")
        XCTAssertEqual(PaceGoal.Week(endsOn: today, pages: 21, minutes: 20).amount(.minutes), 20)
    }

    func testCountsWhatTheDailyGoalDoesOrWhatThereIsToGoBy() {
        XCTAssertEqual(PaceGoal.startingUnit(usual: .minutes, average: DailyAverage(pages: 20, minutes: 30)), .minutes)
        XCTAssertEqual(PaceGoal.startingUnit(usual: .minutes, average: DailyAverage(pages: 20, minutes: 0)), .pages)
        XCTAssertEqual(PaceGoal.startingUnit(usual: .minutes, average: DailyAverage(pages: 0, minutes: 0)), .minutes)
    }

    func testStartsAFifthAboveWhatYouReadNow() {
        XCTAssertEqual(PaceGoal.suggestTarget(average: 18, unit: .pages), 22)
        XCTAssertEqual(PaceGoal.suggestTarget(average: 2, unit: .pages), 3)
        XCTAssertEqual(PaceGoal.suggestTarget(average: 499, unit: .pages), 500)
    }

    func testEndsWithAMonthThreeWeeksAwayAtLeast() {
        XCTAssertEqual(PaceGoal.suggestEnd(today: "2026-12-24"), "2027-01-31")
        XCTAssertEqual(PaceGoal.suggestEnd(today: "2027-02-03"), "2027-02-28")
        XCTAssertEqual(PaceGoal.suggestEnd(today: "2027-01-31"), "2027-02-28")
    }

    func testComparesThePastWeekWithWhereYouStarted() {
        XCTAssertEqual(
            goal.progress(now: 21, today: today),
            .init(headline: "21 pages a day, up from 18", detail: "Your goal is 22 by January 31.", reached: false, over: false)
        )
        XCTAssertEqual(goal.progress(now: 18, today: today).headline, "18 pages a day, right where you started")
        XCTAssertEqual(goal.progress(now: 12, today: today).headline, "12 pages a day this past week. You started at 18.")
        let minutes = PaceGoal(unit: .minutes, from: 18, target: 22, endsOn: "2027-01-31").progress(now: 25, today: today)
        XCTAssertEqual(minutes.headline, "25 minutes a day, up from 18")
        XCTAssertEqual(minutes.detail, "You reached your goal of 22.")
        XCTAssertTrue(minutes.reached)
    }

    func testAsksForANewOneOnceTheDayHasPassed() {
        let late = goal.progress(now: 20, today: "2027-02-02")
        XCTAssertEqual(late.detail, "Your goal was 22 by January 31. Ready for a new one?")
        XCTAssertTrue(late.over)
    }

    func testReadsWhatTheWebsiteSends() throws {
        let sent = Data(#"{"unit":"minutes","from":20,"target":24,"endsOn":"2027-01-31"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(PaceGoal.self, from: sent), PaceGoal(unit: .minutes, from: 20, target: 24, endsOn: "2027-01-31"))
    }
}
