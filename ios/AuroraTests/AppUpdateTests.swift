import XCTest
@testable import Aurora

final class AppUpdateTests: XCTestCase {
    private let latest = AppUpdate.Latest(
        version: "1.2.0", testflightBuild: 20,
        appStoreUrl: URL(string: "https://apps.apple.com/app/id6845326440")!,
        testflightUrl: URL(string: "itms-beta://beta.itunes.apple.com/v1/app/6845326440")!
    )

    func testAppStoreCopyHearsAboutNewerVersionsOnly() {
        let older = AppUpdate.Installed(version: "1.1.0", build: 15, testFlight: false)
        XCTAssertEqual(AppUpdate.available(latest: latest, installed: older), .appStore(version: "1.2.0"))
        let current = AppUpdate.Installed(version: "1.2.0", build: 18, testFlight: false)
        XCTAssertNil(AppUpdate.available(latest: latest, installed: current))
        // A newer TestFlight build means nothing to someone on the App Store copy.
        var onlyBeta = latest
        onlyBeta.version = "1.2"
        XCTAssertNil(AppUpdate.available(latest: onlyBeta, installed: current))
    }

    func testTestFlightCopyHearsAboutNewerBuildsFirst() {
        let tester = AppUpdate.Installed(version: "1.2.0", build: 19, testFlight: true)
        XCTAssertEqual(AppUpdate.available(latest: latest, installed: tester), .testFlight(build: 20))
        let upToDate = AppUpdate.Installed(version: "1.2.0", build: 20, testFlight: true)
        XCTAssertNil(AppUpdate.available(latest: latest, installed: upToDate))
        // Stopped testing long ago: the App Store has moved on.
        let lapsed = AppUpdate.Installed(version: "1.0.0", build: 30, testFlight: true)
        XCTAssertEqual(AppUpdate.available(latest: latest, installed: lapsed), .appStore(version: "1.2.0"))
    }

    func testAsksOnlyACopyThatIsTooOldAndHasSomethingToGet() {
        var latest = latest
        let old = AppUpdate.Installed(version: "1.1.0", build: 15, testFlight: false)
        XCTAssertFalse(AppUpdate.isNeeded(latest: latest, installed: old), "the website doesn't say")
        latest.oldest = "1.1.0"
        XCTAssertFalse(AppUpdate.isNeeded(latest: latest, installed: old))
        latest.oldest = "1.2.0"
        XCTAssertTrue(AppUpdate.isNeeded(latest: latest, installed: old))
        XCTAssertFalse(AppUpdate.isNeeded(latest: latest, installed: .init(version: "1.2.0", build: 18, testFlight: false)))
        latest.version = "1.1.0"
        XCTAssertFalse(AppUpdate.isNeeded(latest: latest, installed: old), "nothing newer to get yet")
    }

    func testNothingKnownMeansNoCard() {
        let empty = AppUpdate.Latest(version: nil, testflightBuild: nil, appStoreUrl: latest.appStoreUrl, testflightUrl: latest.testflightUrl)
        XCTAssertNil(AppUpdate.available(latest: empty, installed: .init(version: "1.0.0", build: 1, testFlight: true)))
    }

    func testComparesVersionsByNumber() {
        XCTAssertGreaterThan(AppUpdate.compare("1.10.0", "1.9.0"), 0)
        XCTAssertEqual(AppUpdate.compare("1.1", "1.1.0"), 0)
        XCTAssertLessThan(AppUpdate.compare("1.1.0", "1.1.1"), 0)
    }

    func testDecodesTheWebsitesAnswer() throws {
        let json = #"{"version":"1.1.0","oldest":"1.0.0","testflightBuild":15,"appStoreUrl":"https://apps.apple.com/app/id6845326440","testflightUrl":"itms-beta://beta.itunes.apple.com/v1/app/6845326440"}"#
        let decoded = try JSONDecoder().decode(AppUpdate.Latest.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.version, "1.1.0")
        XCTAssertEqual(decoded.oldest, "1.0.0")
        XCTAssertEqual(decoded.testflightBuild, 15)
        let empty = #"{"version":null,"testflightBuild":null,"appStoreUrl":"https://apps.apple.com/app/id6845326440","testflightUrl":"itms-beta://beta.itunes.apple.com/v1/app/6845326440"}"#
        XCTAssertNil(try JSONDecoder().decode(AppUpdate.Latest.self, from: Data(empty.utf8)).version)
    }

    func testEachUpdateHasItsOwnDismissal() {
        XCTAssertNotEqual(AppUpdate.appStore(version: "1.2.0").dismissKey, AppUpdate.appStore(version: "1.3.0").dismissKey)
        XCTAssertNotEqual(AppUpdate.testFlight(build: 20).dismissKey, AppUpdate.appStore(version: "20").dismissKey)
    }
}
