import XCTest
@testable import Aurora

/// The monthly wrap's choices: the same cases as src/domain/month-wrap.test.ts.
final class MonthWrapTests: XCTestCase {
    private func keys(_ stats: [MonthWrap.Stat]) -> [String] { stats.map(\.rawValue) }

    func testOffersTheSameNumbersInTheSameOrder() {
        XCTAssertEqual(keys(MonthWrap.Stat.allCases), ["books", "pages", "hours", "days", "streak", "best_day", "top_rated"])
        XCTAssertEqual(MonthWrap.max, 4)
    }

    func testOpensOnLastMonthDuringAMonthsFirstWeek() {
        let months = ["2026-12", "2026-11", "2026-09"]
        XCTAssertEqual(MonthWrap.defaultMonth(months, today: "2026-12-03"), "2026-11")
        XCTAssertEqual(MonthWrap.defaultMonth(months, today: "2026-12-07"), "2026-11")
        XCTAssertEqual(MonthWrap.defaultMonth(months, today: "2026-12-08"), "2026-12")
        XCTAssertEqual(MonthWrap.defaultMonth(["2026-12", "2026-10"], today: "2026-12-02"), "2026-12")
        XCTAssertEqual(MonthWrap.defaultMonth(["2026-12"], today: "2027-01-02"), "2026-12")
        XCTAssertEqual(MonthWrap.defaultMonth(["2026-10"], today: "2026-12-20"), "2026-10")
        XCTAssertNil(MonthWrap.defaultMonth([], today: "2026-12-20"))
        XCTAssertEqual(MonthWrap.monthBefore("2027-01-15"), "2026-12")
    }

    func testStartsWithTheFirstFourNumbersTheMonthHas() {
        XCTAssertEqual(keys(MonthWrap.defaultPicks([.books, .pages, .hours, .days, .streak])), ["books", "pages", "hours", "days"])
        XCTAssertEqual(keys(MonthWrap.defaultPicks([.pages, .days])), ["pages", "days"])
    }

    func testTicksNumbersOnAndOffInTheUsualOrderBetweenOneAndFour() {
        XCTAssertEqual(keys(MonthWrap.toggle([.books, .days], .pages)), ["books", "pages", "days"])
        XCTAssertEqual(keys(MonthWrap.toggle([.books, .days], .days)), ["books"])
        XCTAssertEqual(keys(MonthWrap.toggle([.books], .books)), ["books"])
        XCTAssertEqual(keys(MonthWrap.toggle([.books, .pages, .hours, .days], .streak)), ["books", "pages", "hours", "days"])
        XCTAssertFalse(MonthWrap.canToggle([.books], .books))
        XCTAssertTrue(MonthWrap.canToggle([.books], .pages))
        XCTAssertFalse(MonthWrap.canToggle([.books, .pages, .hours, .days], .streak))
        XCTAssertTrue(MonthWrap.canToggle([.books, .pages, .hours, .days], .days))
    }

    func testReadsTheWebsitesMonthsAndSkipsNumbersItDoesNotKnow() throws {
        let json = """
        {"months":[{"month":"2026-11","title":"November 2026","hasCovers":true,"stats":[
          {"stat":"books","name":"Books finished","text":"4 books finished"},
          {"stat":"from_the_future","name":"New","text":"9 new things"},
          {"stat":"top_rated","name":"Top rated book","text":"Top rated: Piranesi"}]}]}
        """
        struct Reply: Decodable { let months: [MonthWrap.Month] }
        let month = try XCTUnwrap(JSONDecoder().decode(Reply.self, from: Data(json.utf8)).months.first)
        XCTAssertEqual(month.title, "November 2026")
        XCTAssertTrue(month.hasCovers)
        XCTAssertEqual(keys(month.available), ["books", "top_rated"])
        XCTAssertEqual(month.stats.last?.text, "Top rated: Piranesi")
    }

    func testThePictureIsAskedForByMonthAndNamedAfterIt() {
        let request = ShareCard.Request(.month(month: "2026-11", title: "November 2026", show: [.books, .topRated], covers: true))
        XCTAssertEqual(request.payload["kind"], "month")
        XCTAssertEqual(request.payload["month"], "2026-11")
        XCTAssertEqual(request.payload["tz"], TimeZone.current.identifier)
        XCTAssertEqual(request.fileName, "november-2026-in-books.png")
        XCTAssertEqual(request.link, AppConfig.webURL)
    }

    func testTodayIsTheDevicesDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let day = calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 12))!
        XCTAssertEqual(MonthWrap.today(day, calendar: calendar), "2027-01-05")
    }
}
