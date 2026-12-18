import XCTest
@testable import Aurora

/// Settings → Log Audible from a screenshot: what the Shortcuts action did last (still kept for
/// people who set it up) and the bookworms.live/audible link. The steps' wording is checked
/// against the website's in src/domain/audible-screenshot.test.ts.
final class AudibleSetupTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    func testStatusSaysWhetherItWorked() {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let saved = AudibleLogStatus(outcome: .saved, at: now.addingTimeInterval(-600))
        XCTAssertFalse(saved.isProblem)
        XCTAssertTrue(saved.summary(now: now, calendar: calendar).hasPrefix("Working. Last saved today at"))

        let unlinked = AudibleLogStatus(outcome: .noScreenshot, at: now.addingTimeInterval(-86_400))
        XCTAssertTrue(unlinked.isProblem)
        XCTAssertTrue(unlinked.summary(now: now, calendar: calendar).contains("yesterday at"))
        XCTAssertTrue(unlinked.summary(now: now, calendar: calendar).contains("no screenshot reached Book Worms"))
    }

    func testStatusIsKept() {
        let defaults = UserDefaults(suiteName: "AudibleSetupTests")!
        defaults.removePersistentDomain(forName: "AudibleSetupTests")
        XCTAssertNil(AudibleLogStatus.load(from: defaults))
        let at = Date(timeIntervalSince1970: 1_797_000_000)
        AudibleLogStatus.record(.notPlayer, at: at, in: defaults)
        XCTAssertEqual(AudibleLogStatus.load(from: defaults), AudibleLogStatus(outcome: .notPlayer, at: at))
    }

    func testTheGuideLinkOpensTheSetupScreen() {
        XCTAssertEqual(DeepLinks.route(for: URL(string: "https://bookworms.live/audible")!), .notification("/audible"))
        XCTAssertEqual(AppNotification.destination(forPath: "/audible"), .audibleSetup)
    }
}
