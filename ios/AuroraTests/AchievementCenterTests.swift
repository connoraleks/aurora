import SwiftUI
import XCTest
@testable import Aurora

/// New achievements show moments after what earned them, once each: the same rules as
/// src/domain/soon.test.ts and newUnlocks in src/domain/achievements.test.ts.
@MainActor
final class AchievementCenterTests: XCTestCase {
    /// Stands in for the account: what it would award, and how often it was asked.
    private final class Account {
        var unseen: [AchievementUnlock] = []
        var checks = 0
        var marked = 0
        var fails = false
        var takes: Duration = .zero
    }

    private func unlock(_ key: String, _ level: Int = 1, backfilled: Bool = false) -> AchievementUnlock {
        AchievementUnlock(key: key, level: level, backfilled: backfilled)
    }

    private func signedIn(_ account: Account) async throws -> AchievementCenter {
        let center = AchievementCenter(wait: .milliseconds(20))
        center.attach(source(account))
        try await settle()
        return center
    }

    private func source(_ account: Account) -> AchievementCenter.Source {
        .init(
            unseen: { @MainActor in
                account.checks += 1
                let found = account.unseen
                if account.takes > .zero { try await Task.sleep(for: account.takes) }
                if account.fails { throw URLError(.notConnectedToInternet) }
                return found
            },
            catalog: { [:] },
            markSeen: { @MainActor in
                account.marked += 1
                account.unseen = []
            }
        )
    }

    private func settle(_ milliseconds: Int = 250) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
    }

    func testASaveThatEarnsOneShowsItWithoutLeavingTheScreen() async throws {
        let account = Account()
        let center = try await signedIn(account)
        XCTAssertFalse(center.hasCard)
        account.unseen = [unlock("cheerleader")]
        center.somethingSaved()
        try await settle()
        XCTAssertEqual(center.queue.map(\.key), ["cheerleader"])
        XCTAssertEqual(center.version, 1, "the trophy case reloads")
    }

    /// Both helpers behind the app's action buttons look for new ones, and only after a save.
    func testEveryActionButtonChecksOnceItIsSaved() async throws {
        let account = Account()
        let center = AchievementCenter.shared
        center.attach(source(account))
        defer { center.reset() }
        try await settle(600)
        let before = account.checks
        // Aurora. because a test case has a `perform` of its own (NSObject).
        await Aurora.perform(.constant(nil)) {}
        try await settle(600)
        XCTAssertEqual(account.checks, before + 1)
        let saved = await performed(.constant(nil)) {}
        try await settle(600)
        XCTAssertTrue(saved)
        XCTAssertEqual(account.checks, before + 2)
        let failed = await performed(.constant(nil)) { throw URLError(.notConnectedToInternet) }
        try await settle(600)
        XCTAssertFalse(failed)
        XCTAssertEqual(account.checks, before + 2)
    }

    func testABurstOfSavesIsOneCheck() async throws {
        let account = Account()
        let center = try await signedIn(account)
        let before = account.checks
        for _ in 0 ..< 5 { center.somethingSaved() }
        try await settle()
        XCTAssertEqual(account.checks, before + 1)
    }

    func testASaveDuringACheckGetsAnother() async throws {
        let account = Account()
        let center = try await signedIn(account)
        let before = account.checks
        account.takes = .milliseconds(150)
        center.somethingSaved()
        try await settle(80)
        // The check under way was asked before this was earned.
        account.unseen = [unlock("critic")]
        center.somethingSaved()
        try await settle(600)
        XCTAssertEqual(account.checks, before + 2)
        XCTAssertEqual(center.queue.map(\.key), ["critic"])
    }

    func testShowsEachOneOnceAndMarksThemSeenAtTheEnd() async throws {
        let account = Account()
        let center = try await signedIn(account)
        account.unseen = [unlock("cheerleader")]
        center.somethingSaved()
        try await settle()
        // One more while the card is up: it joins the line, and the first isn't repeated.
        account.unseen = [unlock("cheerleader"), unlock("critic")]
        center.somethingSaved()
        try await settle()
        XCTAssertEqual(center.queue.map(\.key), ["cheerleader", "critic"])
        center.dismiss()
        try await settle()
        XCTAssertEqual(account.marked, 0)
        center.dismiss()
        // Checked before the account has marked them: still not shown again.
        center.somethingSaved()
        try await settle()
        XCTAssertEqual(account.marked, 1)
        XCTAssertFalse(center.hasCard)
    }

    func testOldOnesArriveAsOneSummary() async throws {
        let account = Account()
        account.unseen = [unlock("bookworm", backfilled: true), unlock("critic", backfilled: true), unlock("explorer")]
        let center = try await signedIn(account)
        XCTAssertEqual(center.summary.count, 2)
        XCTAssertEqual(center.queue.count, 1)
        center.dismiss()
        XCTAssertTrue(center.summary.isEmpty)
        XCTAssertEqual(center.queue.count, 1)
    }

    func testAFailedCheckIsQuietAndTheNextSaveTriesAgain() async throws {
        let account = Account()
        let center = try await signedIn(account)
        account.unseen = [unlock("critic")]
        account.fails = true
        center.somethingSaved()
        try await settle()
        XCTAssertFalse(center.hasCard)
        account.fails = false
        center.somethingSaved()
        try await settle()
        XCTAssertTrue(center.hasCard)
    }

    func testComingBackChecksOnlyNowAndThen() async throws {
        let account = Account()
        let center = try await signedIn(account)
        let before = account.checks
        center.cameBack()
        try await settle()
        XCTAssertEqual(account.checks, before)
        center.cameBack(now: .now.addingTimeInterval(AchievementCenter.gap + 1))
        try await settle()
        XCTAssertEqual(account.checks, before + 1)
    }

    func testSignedOutNothingStaysOrArrivesLate() async throws {
        let account = Account()
        let center = try await signedIn(account)
        account.unseen = [unlock("critic")]
        account.takes = .milliseconds(150)
        center.somethingSaved()
        try await settle(80)
        center.reset()
        try await settle(400)
        XCTAssertFalse(center.hasCard)
        let checks = account.checks
        center.somethingSaved()
        try await settle()
        XCTAssertEqual(account.checks, checks)
    }
}
