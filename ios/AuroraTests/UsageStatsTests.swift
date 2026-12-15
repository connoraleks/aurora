import XCTest
@testable import Aurora

/// Usage stats (ios/Aurora/Services/UsageStats.swift). The names and values themselves are
/// compared with the website's by src/domain/usage-parity.test.ts; these cover the rules.
final class UsageStatsTests: XCTestCase {
    func testAScreenCountsOnceADayPerPerson() {
        let first = UsageStats.countScreenOnce(stored: nil, screen: "Home", day: "2026-12-15", who: "abc")
        XCTAssertTrue(first.send)
        let again = UsageStats.countScreenOnce(stored: first.next, screen: "Home", day: "2026-12-15", who: "abc")
        XCTAssertFalse(again.send)
        let other = UsageStats.countScreenOnce(stored: again.next, screen: "Library", day: "2026-12-15", who: "abc")
        XCTAssertTrue(other.send)
        // Both are remembered.
        XCTAssertFalse(UsageStats.countScreenOnce(stored: other.next, screen: "Home", day: "2026-12-15", who: "abc").send)
        // A new day, or another account on this phone, starts again.
        XCTAssertTrue(UsageStats.countScreenOnce(stored: other.next, screen: "Home", day: "2026-12-16", who: "abc").send)
        XCTAssertTrue(UsageStats.countScreenOnce(stored: other.next, screen: "Home", day: "2026-12-15", who: "xyz").send)
        // Something unreadable starts again too.
        XCTAssertTrue(UsageStats.countScreenOnce(stored: "not json", screen: "Home", day: "2026-12-15", who: "abc").send)
    }

    func testTheStoredDayReadsLikeTheWebsites() throws {
        // The website writes {"d":…,"u":…,"s":[…]} (countScreenOnce in src/domain/usage-stats.ts).
        let next = UsageStats.countScreenOnce(stored: nil, screen: "Home", day: "2026-12-15", who: "abc").next
        let parsed = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(next.utf8)) as? [String: Any])
        XCTAssertEqual(parsed["d"] as? String, "2026-12-15")
        XCTAssertEqual(parsed["u"] as? String, "abc")
        XCTAssertEqual(parsed["s"] as? [String], ["Home"])
    }

    func testAccountAgeIsABucketNeverADate() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func made(daysAgo: Double) -> Date { now.addingTimeInterval(-daysAgo * 86_400) }
        XCTAssertEqual(UsageStats.accountAge(createdAt: made(daysAgo: 0.5), now: now), "first day")
        XCTAssertEqual(UsageStats.accountAge(createdAt: made(daysAgo: 3), now: now), "first week")
        XCTAssertEqual(UsageStats.accountAge(createdAt: made(daysAgo: 20), now: now), "first month")
        XCTAssertEqual(UsageStats.accountAge(createdAt: made(daysAgo: 400), now: now), "older")
        XCTAssertEqual(UsageStats.accountAge(createdAt: nil, now: now), "older")
    }

    func testLayoutAndThemeComeFromFixedLists() {
        XCTAssertEqual(UsageStats.layoutName(isPad: true, fold: .unknown), "tablet")
        XCTAssertEqual(UsageStats.layoutName(isPad: false, fold: .unknown), "phone")
        XCTAssertEqual(UsageStats.layoutName(isPad: false, fold: .folded), "folded")
        XCTAssertEqual(UsageStats.layoutName(isPad: false, fold: .unfolded), "unfolded")
        XCTAssertEqual(UsageStats.themeName("paper"), "paper")
        XCTAssertEqual(UsageStats.themeName("something typed"), "system")
        XCTAssertEqual(UsageStats.themeName(nil), "system")
    }

    func testEverySignalCarriesTheSharedDetails() {
        let data = UsageStats.details(["Reader.kind": "comic"], layout: "folded", theme: "night", accountAge: "first week", textSize: "L")
        XCTAssertEqual(data["BookWorms.platform"], "ios")
        XCTAssertTrue(["app store", "testflight"].contains(data["BookWorms.channel"] ?? ""))
        XCTAssertEqual(data["BookWorms.layout"], "folded")
        XCTAssertEqual(data["BookWorms.theme"], "night")
        XCTAssertEqual(data["BookWorms.accountAge"], "first week")
        XCTAssertEqual(data["TelemetryDeck.Accessibility.preferredContentSizeCategory"], "L")
        XCTAssertEqual(data["Reader.kind"], "comic")
        XCTAssertNotNil(data["TelemetryDeck.Device.modelName"])
        XCTAssertNotNil(data["TelemetryDeck.Device.systemVersion"])
    }

    func testTheDemoAccountIsListedByHashOnly() {
        XCTAssertEqual(UsageStats.excludedUsers.count, 1)
        XCTAssertTrue(UsageStats.excludedUsers.allSatisfy { $0.count == 64 })
    }

    func testTheSwitchIsReadWithSettingsButNeverSavedWithThem() throws {
        let off = try JSONDecoder().decode(AccountSettings.self, from: Data(#"{"theme":"paper","share_usage_stats":false}"#.utf8))
        XCTAssertFalse(off.shareUsageStats)
        // Missing (an account that never saved settings, or before the column existed) = on.
        XCTAssertTrue(try JSONDecoder().decode(AccountSettings.self, from: Data(#"{"theme":"paper"}"#.utf8)).shareUsageStats)
        // Saving the other settings must not write the switch: a phone that hasn't heard it
        // was turned off on the website would turn it back on.
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(off)) as? [String: Any])
        XCTAssertNil(saved["share_usage_stats"])
        XCTAssertEqual(saved["theme"] as? String, "paper")
    }

    /// "Picked for you" (Settings → Privacy) follows the same rule: read with the other
    /// settings, on unless switched off, and never written back by saving something else.
    func testThePicksSwitchIsReadWithSettingsButNeverSavedWithThem() throws {
        let off = try JSONDecoder().decode(AccountSettings.self, from: Data(#"{"theme":"paper","weekly_picks":false}"#.utf8))
        XCTAssertFalse(off.weeklyPicks)
        XCTAssertTrue(try JSONDecoder().decode(AccountSettings.self, from: Data(#"{"theme":"paper"}"#.utf8)).weeklyPicks)
        XCTAssertTrue(AccountSettings.defaults.weeklyPicks)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(off)) as? [String: Any])
        XCTAssertNil(saved["weekly_picks"])
    }

    func testDiscoverSaysWhenPicksAreOff() {
        XCTAssertTrue(DiscoverSection.picksNote(on: true).contains("switch it off in Settings"))
        XCTAssertTrue(DiscoverSection.picksNote(on: false).hasPrefix("Picked for you is off."))
    }
}
