import XCTest
@testable import Aurora

/// The year's goal in books, pages or hours. The wording cases are the same as "measures a
/// pages or hours goal in its own unit" in src/domain/stats.test.ts.
final class YearGoalTests: XCTestCase {
    private func pace(_ json: String) throws -> ReadingStats.GoalPace {
        try JSONDecoder().decode(ReadingStats.GoalPace.self, from: Data(json.utf8))
    }

    func testYearGoalWording() throws {
        let behind = try pace(#"{"unit":"pages","target":10000,"finished":4000,"percent":40,"delta":-986,"status":"behind","perMonthNeeded":1000,"daysLeft":183}"#)
        XCTAssertEqual(behind.goalUnit, .pages)
        XCTAssertEqual(behind.description, "986 pages behind pace. About 1,000 a month gets you there.")
        XCTAssertEqual(behind.countText, "4,000 of 10,000 pages")

        let onTrack = try pace(#"{"unit":"pages","target":10000,"finished":4900,"percent":49,"delta":-86,"status":"on_track","perMonthNeeded":850,"daysLeft":183}"#)
        XCTAssertEqual(onTrack.description, "Right on track")

        let smashed = try pace(#"{"unit":"pages","target":5000,"finished":6200,"percent":100,"delta":2022,"status":"done","perMonthNeeded":0,"daysLeft":60}"#)
        XCTAssertEqual(smashed.description, "Goal smashed, 1,200 over.")

        let lastStretch = try pace(#"{"unit":"pages","target":10000,"finished":9000,"percent":90,"delta":-397,"status":"behind","perMonthNeeded":1348,"daysLeft":22}"#)
        XCTAssertEqual(lastStretch.description, "1,000 to go, 22 days left.")

        let ahead = try pace(#"{"unit":"hours","target":100,"finished":60,"percent":60,"delta":10,"status":"ahead","perMonthNeeded":6.7,"daysLeft":183}"#)
        XCTAssertEqual(ahead.description, "10 hours ahead of schedule")
        XCTAssertEqual(ahead.countText, "60 of 100 hours")

        let slow = try pace(#"{"unit":"hours","target":100,"finished":40,"percent":40,"delta":-9,"status":"behind","perMonthNeeded":10,"daysLeft":183}"#)
        XCTAssertEqual(slow.description, "9 hours behind pace. About 10 a month gets you there.")
    }

    /// The same cases as "next year's goal" in src/domain/stats.test.ts.
    func testNextYearsGoalIsOfferedInDecember() throws {
        XCTAssertNil(UpcomingGoal.year(on: "2026-11-30"))
        XCTAssertEqual(UpcomingGoal.year(on: "2026-12-01"), 2027)
        XCTAssertEqual(UpcomingGoal.year(on: "2026-12-31"), 2027)
        XCTAssertNil(UpcomingGoal.year(on: "2027-01-01"))

        let set = try JSONDecoder().decode(UpcomingGoal.self, from: Data(#"{"year":2027,"goal":{"unit":"pages","target":5000}}"#.utf8))
        XCTAssertEqual(set.choice, YearGoalChoice(unit: .pages, target: 5000))
        XCTAssertEqual(set.choice?.text, "5,000 pages")
        let unset = try JSONDecoder().decode(UpcomingGoal.self, from: Data(#"{"year":2027,"goal":null}"#.utf8))
        XCTAssertNil(unset.choice)
    }

    /// The same cases as "which year's goal comes first" in src/domain/stats.test.ts.
    func testSettingsShowsOneGoalForBothYears() {
        let books = YearGoalChoice(unit: .books, target: 30)
        let pages = YearGoalChoice(unit: .pages, target: 5000)
        func december(_ now: YearGoalChoice?, _ next: YearGoalChoice?) -> [GoalYear] {
            [GoalYear(year: 2026, goal: now), GoalYear(year: 2027, goal: next, startsLater: true)]
        }
        XCTAssertEqual(december(books, pages).firstShown?.year, 2026)
        XCTAssertEqual(december(books, nil).firstShown?.year, 2026)
        XCTAssertEqual(december(nil, pages).firstShown?.year, 2027)
        XCTAssertEqual(december(nil, nil).firstShown?.year, 2027)
    }

    func testAGoalDraftKnowsWhatChanged() {
        var draft = GoalDraft(YearGoalChoice(unit: .books, target: 30))
        XCTAssertFalse(draft.isChanged)
        draft.count(in: .pages)
        XCTAssertEqual(draft.target, GoalUnit.pages.suggest)
        XCTAssertTrue(draft.isChanged)
        draft.count(in: .books)
        XCTAssertEqual(draft.target, 30)
        XCTAssertFalse(draft.isChanged)
        // A number you changed is still there after a look at another unit.
        draft.target = 42
        draft.count(in: .hours)
        draft.count(in: .books)
        XCTAssertEqual(draft.target, 42)
        XCTAssertTrue(draft.isChanged)
        draft.target = 5000
        XCTAssertEqual(draft.choice, YearGoalChoice(unit: .books, target: GoalUnit.books.max))
        XCTAssertFalse(GoalDraft(nil).isChanged)
        XCTAssertEqual(GoalDraft(nil).choice, YearGoalChoice(unit: .books, target: GoalUnit.books.suggest))
    }

    func testSavingWritesOnlyTheYearsThatChanged() {
        var now = GoalDraft(YearGoalChoice(unit: .books, target: 30))
        var next = GoalDraft(nil)
        XCTAssertEqual(GoalDraft.yearsToSave([2026: now, 2027: next], shown: 2027), [2027])
        // This year's goal changed, then a look at next year: next year still has no goal.
        now.target = 31
        XCTAssertEqual(GoalDraft.yearsToSave([2026: now, 2027: next], shown: 2027), [2026])
        next.target = 40
        XCTAssertEqual(GoalDraft.yearsToSave([2026: now, 2027: next], shown: 2026), [2026, 2027])
    }

    func testAGoalWithoutAUnitCountsBooks() throws {
        // What servers from before goals had units send.
        let behind = try pace(#"{"target":24,"finished":9,"percent":37,"delta":-2,"status":"behind","perMonthNeeded":2.5,"daysLeft":183}"#)
        XCTAssertEqual(behind.goalUnit, .books)
        XCTAssertEqual(behind.description, "2 books behind pace. About 2.5 a month gets you there.")
        XCTAssertEqual(behind.countText, "9 of 24 books")
        let ahead = try pace(#"{"target":24,"finished":13,"percent":54,"delta":1,"status":"ahead","perMonthNeeded":1.9,"daysLeft":183}"#)
        XCTAssertEqual(ahead.description, "1 book ahead of schedule")
        // A unit this app doesn't know reads as books rather than failing the whole screen.
        XCTAssertEqual(try pace(#"{"unit":"chapters","target":5,"finished":1,"percent":20,"delta":0,"status":"on_track","perMonthNeeded":1}"#).goalUnit, .books)
    }

    func testStatsPreferTheGoalWithAUnit() throws {
        let json = #"""
        {"timeZone":"UTC","today":"2027-07-01","streaks":{"current":1,"longest":2,"atRisk":false},
         "thisWeek":{"pages":0,"seconds":0,"activeDays":0},"lastSevenDays":[],
         "year":{"year":2027,"pages":0,"seconds":0,"activeDays":0,"booksFinished":0,"finishedPages":0,"finishedSeconds":0,"finishedByMonth":[0,0,0,0,0,0,0,0,0,0,0,0],"didNotFinish":0},
         "heatmap":[],"allTime":{"pages":0,"seconds":0,"activeDays":0,"booksFinished":0},"hasActivity":false,
         "goal":null,
         "yearGoal":{"unit":"hours","target":100,"finished":60,"percent":60,"delta":10,"status":"ahead","perMonthNeeded":6.7,"daysLeft":183},
         "estimates":{},"dailyGoal":20,"weekDaysGoal":3}
        """#
        // An older website says nothing about the goal card: it doesn't show.
        let stats = try JSONDecoder().decode(ReadingStats.self, from: Data(json.utf8))
        XCTAssertNil(stats.goal)
        XCTAssertEqual(stats.currentGoal?.goalUnit, .hours)
        XCTAssertEqual(stats.weekDaysGoal, 3)
        XCTAssertNil(stats.goalPrompt)
    }

    /// The same words as `goalPromptText` in src/domain/stats.ts, whose test reads this app's.
    @MainActor func testGoalCardSaysWhenItStarts() {
        XCTAssertTrue(GoalPromptCard.text(startsLater: true).hasSuffix("It starts January 1."))
        XCTAssertFalse(GoalPromptCard.text(startsLater: false).contains("January 1"))
    }

    func testUnits() {
        XCTAssertEqual(GoalUnit.allCases.map(\.rawValue), ["books", "pages", "hours"])
        XCTAssertEqual(GoalUnit.allCases.map(\.max), [1000, 500_000, 5000])
        XCTAssertEqual(GoalUnit.allCases.map(\.suggest), [12, 5000, 100])
        XCTAssertEqual(GoalUnit.hours.name(1), "hour")
        XCTAssertEqual(GoalUnit.pages.name(2), "pages")
        XCTAssertEqual(GoalUnit.hours.progress(done: 0, target: 1), "0 of 1 hour")
        XCTAssertEqual(YearGoalChoice(unit: .pages, target: 5000).text, "5,000 pages")
        XCTAssertEqual(YearGoalChoice(unit: .books, target: 1).text, "1 book")
    }

    func testProgressForARing() {
        let pages = YearGoalProgress(year: 2027, unit: .pages, target: 1000, done: 999)
        XCTAssertEqual(pages.percent, 99) // rounded down
        XCTAssertEqual(pages.ringText, "99%")
        XCTAssertEqual(pages.countText, "999 of 1,000 pages")
        let books = YearGoalProgress(year: 2027, unit: .books, target: 24, done: 30)
        XCTAssertEqual(books.ringText, "30")
        XCTAssertEqual(books.fraction, 1)
        XCTAssertEqual(books.percent, 100)
    }

    func testWidgetGoalText() {
        let books = WidgetSnapshot.Goal(year: 2027, target: 24, finished: 18, paceText: "")
        XCTAssertTrue(books.countsBooks)
        XCTAssertEqual(books.headline, "18")
        XCTAssertEqual(books.ofTarget, "of 24")
        XCTAssertEqual(books.spoken, "18 of 24 books this year")

        let pages = WidgetSnapshot.Goal(year: 2027, target: 12_500, finished: 8840, paceText: "", unit: "pages")
        XCTAssertFalse(pages.countsBooks)
        XCTAssertEqual(pages.headline, "70%")
        XCTAssertEqual(pages.shortTarget, "12.5K")
        XCTAssertEqual(pages.ofTarget, "of 12.5K pages")
        XCTAssertEqual(pages.spoken, "8,840 of 12,500 pages this year")

        let hours = WidgetSnapshot.Goal(year: 2027, target: 1, finished: 3, paceText: "", unit: "hours")
        XCTAssertEqual(hours.headline, "100%")
        XCTAssertEqual(hours.ofTarget, "of 1 hour")
        XCTAssertEqual(WidgetSnapshot.Goal(year: 2027, target: 500_000, finished: 0, paceText: "", unit: "pages").shortTarget, "500K")
        XCTAssertEqual(WidgetSnapshot.Goal(year: 2027, target: 5000, finished: 0, paceText: "", unit: "pages").shortTarget, "5K")
    }
}
