@testable import Aurora
import XCTest

/// The same cases as the website's: src/domain/words.test.ts, days.test.ts and color.ts.
final class WordsTests: XCTestCase {
    func testCounts() {
        XCTAssertEqual(Words.formatCount(1234), "1,234")
        XCTAssertEqual(Words.counted(1, "book"), "1 book")
        XCTAssertEqual(Words.counted(1200, "book"), "1,200 books")
        XCTAssertEqual(Words.counted(2, "finish", "finishes"), "2 finishes")
    }

    func testFirstName() {
        XCTAssertEqual(Words.firstName("Ana de la Cruz"), "Ana")
        XCTAssertEqual(Words.firstName("  Leo  "), "Leo")
        XCTAssertEqual(Words.firstName(""), "")
    }

    func testLists() {
        XCTAssertEqual(Words.listed([]), "")
        XCTAssertEqual(Words.listed(["Piranesi"]), "Piranesi")
        XCTAssertEqual(Words.listed(["Piranesi", "Circe"]), "Piranesi and Circe")
        XCTAssertEqual(Words.listed(["Piranesi", "Circe", "Emma"], "or"), "Piranesi, Circe or Emma")
        XCTAssertEqual(Words.listedShort(["Ana", "Leo", "Mo"]), "Ana, Leo and Mo")
        XCTAssertEqual(Words.listedShort(["Ana", "Leo", "Mo", "Priya"]), "Ana, Leo and 2 more")
        XCTAssertEqual(Words.listedShort(["Ana", "Leo", "Mo", "Priya"], rest: "others"), "Ana, Leo and 2 others")
    }

    func testDaysAreShownInUTC() {
        XCTAssertEqual(DateFormatting.text(day: "2026-12-24", "EEE, MMM d"), "Thu, Dec 24")
        XCTAssertEqual(DateFormatting.text(day: "2026-12-24T23:00:00Z", "MMMM d, yyyy"), "December 24, 2026")
        XCTAssertNil(DateFormatting.text(day: "soon", "MMM d"))
        XCTAssertEqual(DateFormatting.monthDay("2027-01-14"), "Jan 14")
        XCTAssertEqual(DateFormatting.weekdayName("2026-12-24"), "Thursday")
        XCTAssertEqual(DateFormatting.weekdayLetter("2026-12-24"), "T")
    }

    func testTodayInThePhonesZone() {
        let now = Date(timeIntervalSince1970: 1_798_160_400)
        XCTAssertEqual(DateFormatting.today(now), DateFormatting.text(now, "yyyy-MM-dd", zone: .current))
    }

    func testTimestampsWithAnyFraction() throws {
        let whole = try XCTUnwrap(Timestamp.date("2027-01-15T08:00:00+00:00"))
        for (text, more) in [("2027-01-15T08:00:00Z", 0), ("2027-01-15T08:00:00.5+00:00", 0.5), ("2027-01-15T08:00:00.123456+00:00", 0.123)] {
            XCTAssertEqual(try XCTUnwrap(Timestamp.date(text)).timeIntervalSince(whole), more, accuracy: 0.0001, text)
        }
        XCTAssertNil(Timestamp.date("yesterday"))
    }

    func testColorMath() throws {
        let blue = try XCTUnwrap(ColorMath.RGB("#5b8def"))
        XCTAssertEqual(blue.hex, "#5b8def")
        let (h, s, l) = blue.hsl
        XCTAssertEqual(ColorMath.RGB(hue: h, s, l).hex, "#5b8def")
        XCTAssertEqual(ColorMath.RGB(0, 0, 0).contrast(ColorMath.RGB(255, 255, 255)), 21, accuracy: 0.001)
        XCTAssertNil(ColorMath.RGB("5b8def"))
        XCTAssertNil(ColorMath.RGB("#5b8de"))
    }
}
