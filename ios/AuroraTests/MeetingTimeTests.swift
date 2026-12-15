import XCTest
@testable import Aurora

/// Meeting times wrap only after a comma, never inside "Jan 4" or "7:00 PM EST".
final class MeetingTimeTests: XCTestCase {
    private let nbsp = "\u{00A0}"

    func testKeepTogetherJoinsDayAndTime() {
        XCTAssertEqual(
            MeetingTime.keepTogether("Mon, Jan 4, 7:00 PM EST"),
            "Mon, Jan\(nbsp)4, 7:00\(nbsp)PM\(nbsp)EST"
        )
    }

    func testKeepTogetherLeavesShortTextAlone() {
        XCTAssertEqual(MeetingTime.keepTogether("Mon"), "Mon")
        XCTAssertEqual(MeetingTime.keepTogether(""), "")
    }

    func testTextUsesNoBreakSpaces() {
        var parts = DateComponents()
        parts.year = 2027; parts.month = 1; parts.day = 4; parts.hour = 19; parts.minute = 0
        let zone = TimeZone(identifier: "America/New_York")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let text = MeetingTime.text(calendar.date(from: parts)!, zone: zone)
        XCTAssertEqual(text, "Mon, Jan\(nbsp)4, 7:00\(nbsp)PM\(nbsp)EST")
    }
}
