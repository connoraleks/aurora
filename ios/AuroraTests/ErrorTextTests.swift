import XCTest
@testable import Aurora

final class ErrorTextTests: XCTestCase {
    func testAlertUsesTheFirstSentenceAsItsTitle() {
        let a = ErrorText.alert("Couldn't save the goal. Try again.")
        XCTAssertEqual(a.title, "Couldn't save the goal")
        XCTAssertEqual(a.message, "Try again.")
    }

    func testOneSentenceIsOnlyATitle() {
        let a = ErrorText.alert("Only a host can do that.")
        XCTAssertEqual(a.title, "Only a host can do that")
        XCTAssertEqual(a.message, "")
    }

    func testALongFirstSentenceKeepsTheGeneralTitle() {
        let long = "That link has already been used by someone else in another club and can't be used a second time. Ask for a new one."
        let a = ErrorText.alert(long)
        XCTAssertEqual(a.title, "Couldn't do that")
        XCTAssertEqual(a.message, long)
    }

    func testConnectionAndDecodingFailuresReadInOurWords() {
        XCTAssertEqual(ErrorText.reason(URLError(.notConnectedToInternet)), ErrorText.offline)
        XCTAssertEqual(ErrorText.reason(URLError(.timedOut)), ErrorText.unreachable)
        let decoding = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "x"))
        XCTAssertEqual(ErrorText.reason(decoding), ErrorText.ourEnd)
        XCTAssertEqual(ErrorText.reason(SocialError.message("That name is taken.")), "That name is taken.")
    }
}
