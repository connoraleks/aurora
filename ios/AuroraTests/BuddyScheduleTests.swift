import XCTest
@testable import Aurora

/// Mirrors src/domain/buddy-schedule.test.ts (the same cases).
final class BuddyScheduleTests: XCTestCase {
    private func numbered(_ n: Int) -> [BuddySchedule.Chapter] {
        (0 ..< n).map { .init(title: "Chapter \($0 + 1)", endPercent: Double($0 + 1) / Double(n) * 100) }
    }

    func testCountsAWeekPerStartedSevenDays() {
        XCTAssertEqual(BuddySchedule.weekCount(startsOn: "2027-01-05", endsOn: "2027-01-05"), 1)
        XCTAssertEqual(BuddySchedule.weekCount(startsOn: "2027-01-05", endsOn: "2027-01-11"), 1)
        XCTAssertEqual(BuddySchedule.weekCount(startsOn: "2027-01-05", endsOn: "2027-01-12"), 2)
        XCTAssertEqual(BuddySchedule.weekCount(startsOn: "2027-01-05", endsOn: "2027-02-01"), 4)
        XCTAssertEqual(BuddySchedule.weekCount(startsOn: "2027-01-05", endsOn: "2028-01-05"), 52)
        XCTAssertEqual(BuddySchedule.weekCount(startsOn: "2027-01-05", endsOn: "2027-01-04"), 0)
    }

    func testSplitsByChapter() {
        let weeks = BuddySchedule.split(startsOn: "2027-01-05", endsOn: "2027-02-01", chapters: numbered(19))
        XCTAssertEqual(weeks.map(\.label), ["Chapters 1–5", "Chapters 6–10", "Chapters 11–14", "Chapters 15–19"])
        XCTAssertEqual(weeks.map(\.startsOn), ["2027-01-05", "2027-01-12", "2027-01-19", "2027-01-26"])
        XCTAssertEqual(weeks.map(\.endsOn), ["2027-01-11", "2027-01-18", "2027-01-25", "2027-02-01"])
        XCTAssertEqual(weeks[3].toPercent, 100)
        XCTAssertEqual(weeks[0].toPercent, 26.32, accuracy: 0.001)
    }

    func testNamesUnnumberedChaptersByTitle() {
        let chapters: [BuddySchedule.Chapter] = [
            .init(title: "Prologue", endPercent: 5), .init(title: "Chapter 1", endPercent: 50),
            .init(title: "Chapter 2", endPercent: 95), .init(title: "Epilogue", endPercent: 100),
        ]
        let weeks = BuddySchedule.split(startsOn: "2027-01-05", endsOn: "2027-01-18", chapters: chapters)
        XCTAssertEqual(weeks.map(\.label), ["Prologue – Chapter 1", "Chapter 2 – Epilogue"])
    }

    func testFallsBackToPagesThenPercents() {
        let pages = BuddySchedule.split(startsOn: "2027-01-05", endsOn: "2027-01-25", chapters: numbered(2), pageCount: 300)
        XCTAssertEqual(pages.map(\.label), ["Pages 1–100", "Pages 101–200", "Pages 201–300"])
        let percents = BuddySchedule.split(startsOn: "2027-01-05", endsOn: "2027-01-25")
        XCTAssertEqual(percents.map(\.label), ["To 33%", "To 66%", "To the end"])
        XCTAssertEqual(percents.map(\.toPercent), [33.33, 66.67, 100])
        XCTAssertEqual(BuddySchedule.split(startsOn: "2027-01-05", endsOn: "2027-01-01"), [])
    }

    func testWording() {
        XCTAssertEqual(BuddySchedule.chapterRangeLabel("Chapter 4", "Chapter 4"), "Chapter 4")
        XCTAssertEqual(BuddySchedule.chapterRangeLabel("ONE", "Chapter Three"), "Chapters 1–3")
        XCTAssertLessThanOrEqual(BuddySchedule.chapterRangeLabel(String(repeating: "x", count: 60), String(repeating: "y", count: 60)).count, 80)
        XCTAssertEqual(BuddySchedule.datesLine(startsOn: "2027-01-05", endsOn: "2027-02-01"), "Jan 5 – Feb 1")
        XCTAssertEqual(BuddySchedule.datesLine(startsOn: "2027-01-05", endsOn: nil), "From Jan 5")
        XCTAssertEqual(BuddySchedule.datesLine(startsOn: nil, endsOn: "2027-02-01"), "Finish by Feb 1")
        XCTAssertNil(BuddySchedule.datesLine(startsOn: nil, endsOn: nil))
    }

    func testFindsThisWeekAndWhereYouStand() {
        let weeks = BuddySchedule.split(startsOn: "2027-01-05", endsOn: "2027-01-18")
        XCTAssertNil(BuddySchedule.currentWeek(weeks, today: "2027-01-04"))
        XCTAssertEqual(BuddySchedule.currentWeek(weeks, today: "2027-01-12"), 1)
        XCTAssertEqual(BuddySchedule.standing(weeks[0], myPercent: 60, today: "2027-01-12"), .done)
        XCTAssertEqual(BuddySchedule.standing(weeks[0], myPercent: 20, today: "2027-01-12"), .behind)
        XCTAssertEqual(BuddySchedule.standing(weeks[1], myPercent: 20, today: "2027-01-12"), .now)
        XCTAssertEqual(BuddySchedule.standing(weeks[1], myPercent: nil, today: "2027-01-06"), .later)
    }
}
