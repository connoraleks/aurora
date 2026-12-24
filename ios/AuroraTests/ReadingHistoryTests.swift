import XCTest
@testable import Aurora

/// The reading history's calendar and answer: the same months, weeks and opening day as
/// src/domain/history.ts (history.test.ts has the same cases).
final class ReadingHistoryTests: XCTestCase {
    func testStepsAMonthEitherWayAcrossAYear() {
        XCTAssertEqual(HistoryCalendar.add(months: 1, to: "2026-12"), "2027-01")
        XCTAssertEqual(HistoryCalendar.add(months: -1, to: "2026-01"), "2025-12")
        XCTAssertEqual(HistoryCalendar.lastDay(of: "2026-02"), "2026-02-28")
        XCTAssertEqual(HistoryCalendar.lastDay(of: "2028-02"), "2028-02-29")
        XCTAssertEqual(HistoryCalendar.lastDay(of: "2026-12"), "2026-12-31")
        XCTAssertEqual(HistoryCalendar.month(of: "2026-12-24"), "2026-12")
    }

    func testLaysAMonthOutInWeeksMondayFirst() {
        let december = HistoryCalendar.weeks(of: "2026-12")
        XCTAssertEqual(december.count, 5)
        XCTAssertEqual(december.first, [nil, "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06"])
        XCTAssertEqual(december.last, ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", nil, nil, nil])
        // February 2027 starts on a Monday and fills four weeks exactly.
        XCTAssertEqual(HistoryCalendar.weeks(of: "2027-02").count, 4)
        XCTAssertEqual(HistoryCalendar.weeks(of: "2027-02").first?.first, "2027-02-01")
        // August 2026 starts on a Saturday and needs six.
        let august = HistoryCalendar.weeks(of: "2026-08")
        XCTAssertEqual(august.count, 6)
        XCTAssertEqual(august.first, [nil, nil, nil, nil, nil, "2026-08-01", "2026-08-02"])
        XCTAssertEqual(august.last?.first, "2026-08-31")
        for week in december + august { XCTAssertEqual(week.count, 7) }
    }

    func testOpensOnTheDayAskedForWhenItIsInTheMonthAndHasCome() {
        let open = { (asked: String?) in HistoryCalendar.dayToShow(month: "2026-12", today: "2026-12-24", lastDayWithReading: "2026-12-03", asked: asked) }
        XCTAssertEqual(open("2026-12-03"), "2026-12-03")
        XCTAssertEqual(open("2026-12-25"), "2026-12-24")
        XCTAssertEqual(open("2026-11-03"), "2026-12-24")
        XCTAssertEqual(open("2026-12-99"), "2026-12-24")
        XCTAssertEqual(open("yesterday"), "2026-12-24")
    }

    func testElseOnTodayOrTheLastDayOfAnEarlierMonthWithAnythingOnIt() {
        XCTAssertEqual(HistoryCalendar.dayToShow(month: "2026-12", today: "2026-12-24", lastDayWithReading: "2026-12-03"), "2026-12-24")
        XCTAssertEqual(HistoryCalendar.dayToShow(month: "2026-11", today: "2026-12-24", lastDayWithReading: "2026-11-12"), "2026-11-12")
        XCTAssertEqual(HistoryCalendar.dayToShow(month: "2026-10", today: "2026-12-24", lastDayWithReading: nil), "2026-10-01")
    }

    func testSaysTheMonthAndTheDayInWords() {
        XCTAssertEqual(HistoryCalendar.monthTitle("2026-12"), "December 2026")
        XCTAssertEqual(HistoryCalendar.dayTitle("2026-12-03", today: "2026-12-24"), "Thursday, December 3")
        XCTAssertEqual(HistoryCalendar.dayTitle("2025-12-31", today: "2026-01-02"), "Wednesday, December 31, 2025")
        XCTAssertEqual(HistoryCalendar.dayNumber("2026-12-03"), "3")
        XCTAssertEqual(HistoryCalendar.dayNumber("2026-12-31"), "31")
    }

    /// One month as /api/v1/history sends it (src/domain/history.ts, HistoryMonth).
    private let answer = #"""
    {"month":"2026-12","today":"2026-12-24","firstMonth":"2026-11","readingDays":"2 reading days","summary":"46 pages · 18m listened",
     "days":[
      {"date":"2026-12-21","level":3,"fixed":false,"summary":"46 pages · 18m listened","books":[
        {"userBookId":"11111111-1111-4111-8111-111111111111","bookId":"22222222-2222-4222-8222-222222222222","title":"The Salt Road",
         "coverUrl":"https://covers.openlibrary.org/b/id/1-L.jpg","summary":"15 pages · 15m read","entries":[
          {"id":59,"format":"physical","percent":58.8,"page":241,"position_seconds":null,"chapter_label":"Chapter 17","note":"The harbor master again.",
           "created_at":"2026-12-22T02:02:00+00:00","minutes":15,"previous_page":226},
          {"id":58,"format":"physical","percent":55.1,"page":226,"position_seconds":null,"chapter_label":null,"note":null,
           "created_at":"2026-12-21T14:00:00+00:00","minutes":null,"previous_page":null}]},
        {"userBookId":"33333333-3333-4333-8333-333333333333","bookId":"44444444-4444-4444-8444-444444444444","title":"The Lantern Keeper",
         "coverUrl":null,"summary":"18m listened","entries":[
          {"id":38,"format":"audiobook","percent":70,"page":null,"position_seconds":25200,"chapter_label":"Chapter 18","note":null,
           "created_at":"2026-12-21T13:52:00+00:00","minutes":null,"previous_page":null}]}]},
      {"date":"2026-12-22","level":0,"fixed":true,"summary":"Marked as read to keep your streak","books":[]}]}
    """#

    func testReadsAMonthAsTheWebsiteSendsIt() throws {
        let month = try JSONDecoder().decode(ReadingHistory.self, from: Data(answer.utf8))
        XCTAssertEqual(month.month, "2026-12")
        XCTAssertEqual(month.firstMonth, "2026-11")
        XCTAssertEqual(month.readingDays, "2 reading days")
        XCTAssertEqual(month.days.map(\.date), ["2026-12-21", "2026-12-22"])
        let day = try XCTUnwrap(month.day("2026-12-21"))
        XCTAssertEqual(day.level, 3)
        XCTAssertEqual(day.books.map(\.title), ["The Salt Road", "The Lantern Keeper"])
        XCTAssertEqual(day.books[0].coverURL?.host, "covers.openlibrary.org")
        XCTAssertNil(day.books[1].coverURL)
        // An entry is the reading log's own (ProgressEvent), with the page of the one before it.
        let entry = day.books[0].entries[0]
        XCTAssertEqual(entry.id, 59)
        XCTAssertEqual(entry.event.summary, "Page 241")
        XCTAssertEqual(entry.event.chapterLabel, "Chapter 17")
        XCTAssertEqual(entry.event.minutes, 15)
        XCTAssertEqual(entry.previousPage, 226)
        XCTAssertNil(day.books[0].entries[1].previousPage)
        XCTAssertEqual(day.books[1].entries[0].event.summary, "7h 0m in")
        XCTAssertEqual(month.day("2026-12-22")?.fixed, true)
        XCTAssertNil(month.day("2026-12-23"))
    }

    func testADeletedEntryLeavesAtOnceAndTakesAnEmptyBookWithIt() throws {
        let month = try JSONDecoder().decode(ReadingHistory.self, from: Data(answer.utf8))
        let one = month.removing(entry: 59)
        XCTAssertEqual(one.day("2026-12-21")?.books[0].entries.map(\.id), [58])
        XCTAssertEqual(one.day("2026-12-21")?.books.count, 2)
        let two = one.removing(entry: 38)
        XCTAssertEqual(two.day("2026-12-21")?.books.map(\.title), ["The Salt Road"])
        // The days themselves stay until the website says what the rest now count.
        XCTAssertEqual(two.days.count, 2)
    }
}
