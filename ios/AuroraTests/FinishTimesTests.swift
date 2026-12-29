import XCTest
@testable import Aurora

/// The same cases as `src/domain/finish-times.test.ts`.
final class FinishTimesTests: XCTestCase {
    private let me = UUID(), ana = UUID()

    private func time(_ name: String, _ days: Int?, by user: UUID = UUID(), format: String? = "ebook", place: Int = 1, day: Int? = nil) -> FinishTime {
        FinishTime(userId: user, username: name, displayName: name, avatarUrl: nil, format: format, place: days == nil ? nil : place, days: days, day: day, progressPercent: nil)
    }

    private func speed(listening: Bool = false, pages: Double = 301, seconds: Double = 25_200, speed: Double? = nil, estimated: Bool = false) -> BookSpeed {
        BookSpeed(bookId: UUID(), title: "Book", coverUrl: nil, listening: listening, pages: pages, seconds: seconds, speed: speed, estimated: estimated)
    }

    func testWhileYouReadItSaysTheDayAndWhereItsHeading() {
        XCTAssertEqual(FinishTimes.courseLine(startedOn: "2026-12-20", finishOn: "2026-12-28", today: "2026-12-24"), "Day 5, on course for 9 days")
        XCTAssertEqual(FinishTimes.courseLine(startedOn: "2026-12-24", finishOn: nil, today: "2026-12-24"), "Day 1")
        XCTAssertEqual(FinishTimes.courseLine(startedOn: "2026-12-24", finishOn: "2026-12-24", today: "2026-12-24"), "Day 1, on course for 1 day")
    }

    func testNoCourseWithoutAStartOrMonthsLater() {
        XCTAssertNil(FinishTimes.courseLine(startedOn: nil, finishOn: "2026-12-28", today: "2026-12-24"))
        XCTAssertNil(FinishTimes.courseLine(startedOn: "2026-12-25", finishOn: nil, today: "2026-12-24"))
        XCTAssertNil(FinishTimes.courseLine(startedOn: "2026-06-01", finishOn: "2027-01-20", today: "2026-12-24"))
        XCTAssertEqual(FinishTimes.courseLine(startedOn: "2026-12-20", finishOn: "2027-12-24", today: "2026-12-24"), "Day 5")
    }

    func testNamesTheQuickestOfTheOthers() {
        XCTAssertNil(FinishTimes.paceNote([time("Connor", 3, by: me)], me: me))
        XCTAssertEqual(FinishTimes.paceNote([time("Connor", 3, by: me), time("Priya Shah", 7)], me: me)?.text, "Priya finished it in 7 days")
        XCTAssertEqual(FinishTimes.paceNote([time("Priya Shah", 7), time("Leo", 1), time("Ana", nil, day: 4)], me: me)?.text, "Quickest so far: Leo, in a day")
    }

    func testAFinishedBookLeadsWithTheDays() {
        let days = ["2026-12-20", "2026-12-21", "2026-12-21", "2026-12-28"]
        let read = FinishTimes.finishedLines(startedOn: "2026-12-20", finishedOn: "2026-12-28", eventDays: days, today: "2026-12-29")
        XCTAssertEqual(read.title, "Read in 9 days")
        XCTAssertEqual(read.detail, "Dec 20 to Dec 28 · 3 sittings")
        let quick = FinishTimes.finishedLines(startedOn: "2026-12-28", finishedOn: "2026-12-28", eventDays: ["2026-12-28"], today: "2026-12-29")
        XCTAssertEqual(quick.title, "Read in a day")
        XCTAssertEqual(quick.detail, "Dec 28")
    }

    func testAYearShowsOnlyWhenItIsntThisOne() {
        XCTAssertEqual(FinishTimes.finishedLines(startedOn: "2025-12-20", finishedOn: "2025-12-28", eventDays: [], today: "2026-12-29").detail, "Dec 20 to Dec 28, 2025")
        XCTAssertEqual(FinishTimes.finishedLines(startedOn: "2025-12-20", finishedOn: "2026-01-02", eventDays: [], today: "2026-12-29").detail, "Dec 20, 2025 to Jan 2")
    }

    func testAFinishedBookFallsBackToTheDayItEnded() {
        let noStart = FinishTimes.finishedLines(startedOn: nil, finishedOn: "2026-12-28", eventDays: ["2026-12-28"], today: "2026-12-29")
        XCTAssertEqual(noStart.title, "Finished Dec 28")
        XCTAssertNil(noStart.detail)
        XCTAssertEqual(FinishTimes.finishedLines(startedOn: "2026-12-29", finishedOn: "2026-12-28", eventDays: [], today: "2026-12-29").title, "Finished Dec 28")
        let noDates = FinishTimes.finishedLines(startedOn: nil, finishedOn: nil, eventDays: ["2026-12-27", "2026-12-28"], today: "2026-12-29")
        XCTAssertEqual(noDates.title, "Finished")
        XCTAssertEqual(noDates.detail, "2 sittings")
    }

    func testSaysHowFarAlongSomeoneReadingIs() {
        XCTAssertEqual(FinishTimes.readingLine(day: 4, percent: 71.6), "is on day 4, at 71%")
    }

    func testNamesAClubsFastestYouFirstWithTies() {
        let you = time("Connor", 4, by: me, format: "physical")
        let second = time("Ana Reyes", 6, by: ana, place: 2)
        XCTAssertNil(FinishTimes.fastestFinish([you], me: me))
        XCTAssertEqual(FinishTimes.fastestFinish([you, second], me: me)?.title, "Fastest finish: you")
        XCTAssertEqual(FinishTimes.fastestFinish([you, second], me: me)?.detail, "4 days, on paper")
        XCTAssertEqual(FinishTimes.fastestFinish([you, second], me: ana)?.title, "Fastest finish: Connor")
        let tie = FinishTimes.fastestFinish([time("Ana Reyes", 4, by: ana), you], me: me)
        XCTAssertEqual(tie?.title, "Fastest finish: you and Ana")
        XCTAssertEqual(tie?.detail, "4 days")
        XCTAssertEqual(FinishTimes.fastestFinish(["a", "b", "c", "d"].map { time($0, 4) }, me: me)?.title, "Fastest finish: a tie of 4")
    }

    func testSpeedIsWholePagesAnHourWithWhatItComesFrom() {
        XCTAssertEqual(FinishTimes.speedValue(speed()), "43")
        XCTAssertEqual(FinishTimes.speedDetail(speed()), "301 pages in 7h 0m")
        XCTAssertEqual(FinishTimes.speedLabel(listening: false, speed: nil), "pages an hour, reading")
        let heard = speed(listening: true, pages: 31, seconds: 2400, speed: 1.5)
        XCTAssertEqual(FinishTimes.speedValue(heard), "47")
        XCTAssertEqual(FinishTimes.speedDetail(heard), "31 pages in 40m, at 1.5×")
        XCTAssertEqual(FinishTimes.speedLabel(listening: true, speed: 1.5), "pages an hour, listening at 1.5×")
        XCTAssertEqual(FinishTimes.speedLabel(listening: true, speed: nil), "pages an hour, listening")
    }

    func testMarksAnEstimateAndWritesASpeedPlainly() {
        let guess = speed(listening: true, pages: 310, seconds: 18_000, speed: 2, estimated: true)
        XCTAssertEqual(FinishTimes.speedValue(guess), "about 62")
        XCTAssertEqual(FinishTimes.speedDetail(guess), "Estimate, from 2× in your last screenshot")
        XCTAssertEqual([2, 1.25, 1.04, 0.75].map(FinishTimes.speedText), ["2×", "1.25×", "1.05×", "0.75×"])
    }

    func testAddsBooksUpAndOnlyEstimatesWhenNothingWasMeasured() {
        let measured = [speed(listening: true, pages: 40, seconds: 3600, speed: 1), speed(listening: true, pages: 80, seconds: 3600, speed: 2)]
        let guess = speed(listening: true, pages: 310, seconds: 12_000, speed: 3, estimated: true)
        let all = FinishTimes.overall([guess] + measured + [speed(pages: 50, seconds: 3600), speed(pages: 30, seconds: 3600)])
        XCTAssertEqual(all.reading?.pages, 80)
        XCTAssertEqual(all.reading?.seconds, 7200)
        XCTAssertEqual(all.listening?.pages, 120)
        XCTAssertEqual(all.listening?.speed, 1.5)
        XCTAssertEqual(all.listening?.estimated, false)
        XCTAssertEqual(FinishTimes.overall([guess, speed(listening: true, speed: 1, estimated: true)]).listening, guess)
        XCTAssertNil(FinishTimes.overall([]).reading)
        XCTAssertNil(FinishTimes.overall([]).listening)
    }

    func testQuickestReadsAreInPagesADay() {
        XCTAssertEqual(FinishTimes.pagesADay(pages: 357, days: 4), "89 a day")
        XCTAssertEqual(FinishTimes.quickDetail(pages: 357, days: 4), "357 pages in 4 days")
        XCTAssertEqual(FinishTimes.quickDetail(pages: 1, days: 1), "1 page in 1 day")
    }

    func testDecodesWhatTheDatabaseSends() throws {
        let times = #"[{"user_id":"6f1c2c1e-6b1d-4a80-9a7e-0f3f4d5c6b7a","username":"ana","display_name":"Ana","avatar_url":null,"format":null,"place":1,"days":4}]"#
        XCTAssertEqual(try JSONDecoder().decode([FinishTime].self, from: Data(times.utf8)).first?.days, 4)
        let speeds = #"[{"book_id":"6f1c2c1e-6b1d-4a80-9a7e-0f3f4d5c6b7a","title":"B","cover_url":null,"listening":true,"pages":31.4,"seconds":2400,"speed":1.5,"estimated":false,"last_at":"2026-12-28T10:00:00Z"}]"#
        XCTAssertEqual(try JSONDecoder().decode([BookSpeed].self, from: Data(speeds.utf8)).first?.speed, 1.5)
    }
}
