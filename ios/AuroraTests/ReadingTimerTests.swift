import XCTest
@testable import Aurora

/// The same cases as src/domain/reading-timer.test.ts.
final class ReadingTimerTests: XCTestCase {
    func testLogFillUsesASittingsTime() {
        XCTAssertNil(ReadingTimer.logFill(timedMinutes: nil).minutes)
        XCTAssertEqual(ReadingTimer.logFill(timedMinutes: 45).minutes, 45)
        XCTAssertEqual(ReadingTimer.logFill(timedMinutes: 45).note, "Saving ends the timer. Change the time if you stepped away.")
        XCTAssertEqual(ReadingTimer.logFill(timedMinutes: ReadingTimer.longMinutes).minutes, 240)
    }

    func testLogFillAsksWhenTheTimerWasProbablyLeftOn() {
        let overnight = ReadingTimer.logFill(timedMinutes: 555)
        XCTAssertNil(overnight.minutes)
        XCTAssertTrue(overnight.note.contains("Your timer ran for 9 hr 15 min,"))
        XCTAssertTrue(ReadingTimer.logFill(timedMinutes: 1440).note.contains("ran for a day or more,"))
    }
}
