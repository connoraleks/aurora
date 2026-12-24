import XCTest
@testable import Aurora

/// The same cases as src/domain/finish-by.test.ts.
final class FinishPlanTests: XCTestCase {
    private let today = "2026-12-24"
    private let paper = FinishPlan.Copy(percent: 44, pages: 410)

    func testSharesWhatIsLeftOverTheDaysLeft() throws {
        // 230 pages over 18 days, today and the last day included.
        let plan = try XCTUnwrap(FinishPlan(paper, finishBy: "2027-01-10", today: today, average: DailyAverage(pages: 21, minutes: 0)))
        XCTAssertEqual(plan.unit, .pages)
        XCTAssertEqual(plan.perDay, 13)
        XCTAssertEqual(plan.perDayText, "13 pages a day")
        XCTAssertEqual(plan.fits, true)
        XCTAssertEqual(plan.paceNote, "You read about 21 pages a day now, so this fits.")
        XCTAssertEqual(FinishPlan(paper, finishBy: today, today: today, average: nil)?.perDayText, "230 pages today")
    }

    func testSaysWhenYoudGetThereAtTodaysPace() throws {
        let plan = try XCTUnwrap(FinishPlan(paper, finishBy: "2026-12-30", today: today, average: DailyAverage(pages: 10, minutes: 0)))
        XCTAssertEqual(plan.perDay, 33)
        XCTAssertEqual(plan.fits, false)
        XCTAssertEqual(plan.paceNote, "You read about 10 pages a day now. At that pace you'd finish by January 15.")
    }

    func testCountsMinutesForAudioAndPercentWithoutALength() throws {
        let average = DailyAverage(pages: 5, minutes: 30)
        let audio = try XCTUnwrap(FinishPlan(.init(percent: 50, isAudio: true, pages: 400, seconds: 36_000), finishBy: "2027-01-02", today: today, average: average))
        XCTAssertEqual(audio.unit, .minutes)
        XCTAssertEqual(audio.perDayText, "30 minutes a day")
        XCTAssertEqual(audio.fits, true)
        let unknown = try XCTUnwrap(FinishPlan(.init(percent: 0, isAudio: true, pages: 400), finishBy: "2027-01-02", today: today, average: average))
        XCTAssertEqual(unknown.perDayText, "10% a day")
        XCTAssertNil(unknown.fits)
        XCTAssertNil(unknown.paceNote)
        XCTAssertEqual(FinishPlan(.init(percent: 99.8, pages: 300), finishBy: "2027-01-02", today: today, average: nil)?.perDayText, "1 page a day")
    }

    func testNoPlanOnceTheDayHasPassedOrTheBookIsDone() {
        XCTAssertNil(FinishPlan(paper, finishBy: "2026-12-23", today: today, average: nil))
        XCTAssertEqual(FinishPlan.line(nil, finishBy: "2026-12-23", today: today), "That day has passed. Pick a new one.")
        XCTAssertNil(FinishPlan(.init(percent: 100, pages: 410), finishBy: "2027-01-10", today: today, average: nil))
    }

    func testLabelsNameTheDateAndTheClub() {
        func goal(_ day: String, club: FinishGoal.Club? = nil) -> FinishGoal {
            FinishGoal(userBookId: UUID(), bookId: UUID(), finishBy: day, remind: true, club: club)
        }
        XCTAssertEqual(goal("2026-12-30").label(today: today), "By December 30")
        XCTAssertEqual(goal("2027-01-14", club: .init(id: UUID(), name: "Early Birds")).label(today: today), "For Early Birds, January 14")
        XCTAssertEqual(goal("2027-12-01").label(today: today), "By December 1, 2027")
    }

    func testReadsTheGoalsTheStatsSend() throws {
        let json = #"""
        [{"userBookId":"6f0c7a6e-0d0f-4d5a-9f2e-0a4b1c2d3e4f","bookId":"7f0c7a6e-0d0f-4d5a-9f2e-0a4b1c2d3e4f","finishBy":"2027-01-10","remind":true,"club":null},
         {"userBookId":"8f0c7a6e-0d0f-4d5a-9f2e-0a4b1c2d3e4f","bookId":"9f0c7a6e-0d0f-4d5a-9f2e-0a4b1c2d3e4f","finishBy":"2027-01-14","remind":false,"club":{"id":"af0c7a6e-0d0f-4d5a-9f2e-0a4b1c2d3e4f","name":"Early Birds"}}]
        """#
        let goals = try JSONDecoder().decode([FinishGoal].self, from: Data(json.utf8))
        XCTAssertNil(goals[0].club)
        XCTAssertEqual(goals[1].club?.name, "Early Birds")
    }

    /// The same words and link as "finish_behind" in src/domain/notifications.ts.
    func testTheReminderReadsLikeTheWebsite() throws {
        let json = #"""
        {"id":"6f0c7a6e-0d0f-4d5a-9f2e-0a4b1c2d3e4f","kind":"finish_behind","club_id":null,"created_at":"2026-12-24T13:00:00Z","updated_at":"2026-12-24T13:00:00Z","read_at":null,
         "data":{"book_id":"7F0C7A6E-0D0F-4D5A-9F2E-0A4B1C2D3E4F","book_title":"The Lantern Coast","finish_by":"2027-01-10","per_day":16,"per_day_unit":"pages"}}
        """#
        let note = try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
        XCTAssertEqual(note.text().title, "You're a little behind in The Lantern Coast")
        XCTAssertEqual(note.text().body, "16 pages a day gets you there by January 10.")
        XCTAssertEqual(note.destination, .book(UUID(uuidString: "7F0C7A6E-0D0F-4D5A-9F2E-0A4B1C2D3E4F")!))
        XCTAssertEqual(NotifyPrefs.defaults["goals"], .init(push: true, email: false))
    }

    /// A date on a book that isn't started: "behind" would be the wrong word.
    func testTheReminderForABookNotStartedSaysSo() throws {
        let json = #"""
        {"id":"6f0c7a6e-0d0f-4d5a-9f2e-0a4b1c2d3e4f","kind":"finish_behind","club_id":null,"created_at":"2026-12-24T13:00:00Z","updated_at":"2026-12-24T13:00:00Z","read_at":null,
         "data":{"book_id":"7F0C7A6E-0D0F-4D5A-9F2E-0A4B1C2D3E4F","book_title":"Kite Season","finish_by":"2027-01-10","started":false,"per_day":20,"per_day_unit":"pages"}}
        """#
        let note = try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
        XCTAssertEqual(note.text().title, "Time to start Kite Season")
        XCTAssertEqual(note.text().body, "20 pages a day gets you there by January 10.")
    }
}
