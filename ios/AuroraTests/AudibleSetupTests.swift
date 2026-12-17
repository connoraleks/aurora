import XCTest
@testable import Aurora

/// Settings → Log Audible automatically: the status line, the shortcut link check and the
/// bookworms.live/audible link. The steps' wording is checked against the website's in
/// src/domain/audible-shortcut.test.ts.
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

    func testOnlyOpensShortcutsOwnLinks() {
        XCTAssertTrue(AudibleShortcutLink.accepts(URL(string: "https://www.icloud.com/shortcuts/0123abcd")!))
        XCTAssertFalse(AudibleShortcutLink.accepts(URL(string: "http://www.icloud.com/shortcuts/0123abcd")!))
        XCTAssertFalse(AudibleShortcutLink.accepts(URL(string: "https://example.com/shortcuts/0123abcd")!))
        XCTAssertFalse(AudibleShortcutLink.accepts(URL(string: "https://www.icloud.com/photos/0123abcd")!))
    }

    func testTheGuideLinkOpensTheSetupScreen() {
        XCTAssertEqual(DeepLinks.route(for: URL(string: "https://bookworms.live/audible")!), .notification("/audible"))
        XCTAssertEqual(AppNotification.destination(forPath: "/audible"), .audibleSetup)
    }
}
