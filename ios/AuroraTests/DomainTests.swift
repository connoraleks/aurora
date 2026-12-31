import ReaderKit
import XCTest
@testable import Aurora

final class ISBNTests: XCTestCase {
    func testAcceptsIsbn13Forms() {
        XCTAssertEqual(ISBN.isbn13(from: "urn:isbn:9780441172719"), "9780441172719")
        XCTAssertEqual(ISBN.isbn13(from: "978-0-441-17271-9"), "9780441172719")
        XCTAssertEqual(ISBN.isbn13(from: "ISBN 978 0 441 17271 9"), "9780441172719")
    }

    func testConvertsIsbn10() {
        XCTAssertEqual(ISBN.isbn13(from: "0441172717"), "9780441172719")
        XCTAssertEqual(ISBN.isbn13(from: "urn:isbn:080442957X"), "9780804429573")
    }

    func testRejectsOtherIdentifiers() {
        XCTAssertNil(ISBN.isbn13(from: "urn:uuid:3b5c4a5e-1c1a-4f7e-9a6b-1d2c3e4f5a6b"))
        XCTAssertNil(ISBN.isbn13(from: "9780441172718")) // bad check digit
        XCTAssertNil(ISBN.isbn13(from: "1234567890123")) // not a 978/979 prefix
        XCTAssertNil(ISBN.isbn13(from: ""))
        XCTAssertNil(ISBN.isbn13(from: nil))
    }
}

final class TitleMatchTests: XCTestCase {
    func testIgnoresCaseArticlesPunctuationAndSubtitle() {
        XCTAssertTrue(TitleMatch.matches("The Name of the Wind", "name of the wind"))
        XCTAssertTrue(TitleMatch.matches("Dune: Deluxe Edition", "Dune"))
        XCTAssertTrue(TitleMatch.matches("Les Misérables", "les miserables"))
        XCTAssertTrue(TitleMatch.matches("Project Hail Mary!", "Project Hail Mary"))
    }

    func testDifferentTitlesDoNotMatch() {
        XCTAssertFalse(TitleMatch.matches("Dune Messiah", "Dune"))
        XCTAssertFalse(TitleMatch.matches("", ""))
        XCTAssertFalse(TitleMatch.matches("The", "A"))
    }
}

final class ProgressPolicyTests: XCTestCase {
    private let policy = ProgressPolicy()
    private let now = Date(timeIntervalSince1970: 1_000_000)

    func testPercentFromTotalProgression() {
        XCTAssertEqual(ProgressPolicy.percent(fromTotalProgression: 0.12345), 12.35)
        XCTAssertEqual(ProgressPolicy.percent(fromTotalProgression: 1.2), 100)
        XCTAssertEqual(ProgressPolicy.percent(fromTotalProgression: -0.1), 0)
        XCTAssertNil(ProgressPolicy.percent(fromTotalProgression: nil))
        XCTAssertNil(ProgressPolicy.percent(fromTotalProgression: .nan))
    }

    func testFirstSyncOnceReadingStarts() {
        XCTAssertTrue(policy.shouldSync(percent: 0.5, lastSyncedPercent: nil, lastSyncedAt: nil, now: now))
        XCTAssertFalse(policy.shouldSync(percent: 0, lastSyncedPercent: nil, lastSyncedAt: nil, now: now))
    }

    func testSmallMovesWaitUntilAStepOrTheInterval() {
        let recent = now.addingTimeInterval(-30)
        XCTAssertFalse(policy.shouldSync(percent: 10.5, lastSyncedPercent: 10, lastSyncedAt: recent, now: now))
        XCTAssertTrue(policy.shouldSync(percent: 11, lastSyncedPercent: 10, lastSyncedAt: recent, now: now))
        let old = now.addingTimeInterval(-300)
        XCTAssertTrue(policy.shouldSync(percent: 10.5, lastSyncedPercent: 10, lastSyncedAt: old, now: now))
    }

    func testProgressPolicyNeverSyncsBackwards() {
        XCTAssertFalse(policy.shouldSync(percent: 0.3, lastSyncedPercent: 62, lastSyncedAt: nil, force: true))
        XCTAssertFalse(policy.shouldSync(percent: 61, lastSyncedPercent: 62, lastSyncedAt: Date.distantPast))
        XCTAssertFalse(policy.shouldSync(percent: 9, lastSyncedPercent: 10, lastSyncedAt: now.addingTimeInterval(-30), now: now))
        XCTAssertTrue(policy.shouldSync(percent: 63.5, lastSyncedPercent: 62, lastSyncedAt: nil))
    }

    /// Progress logged another way (an audiobook, the website) while the file was behind: reading
    /// on in the file, or closing it, must not pull the shelf back.
    func testAFileBehindTheShelfNeverLowersIt() {
        func sends(_ percent: Double, synced: Double?, noted: Double?) -> Bool {
            var file = LocalBook(id: UUID(), fileName: "dune.epub", title: "Dune", authors: [], addedAt: now)
            file.lastSyncedPercent = synced
            file.lastNotedShelfPercent = noted
            return policy.shouldSync(percent: percent, lastSyncedPercent: file.furthestKnownPercent,
                                     lastSyncedAt: .distantPast, now: now, force: true)
        }
        XCTAssertFalse(sends(11, synced: 10, noted: 40))
        XCTAssertFalse(sends(0.18, synced: nil, noted: 14.77), "a file that never sent anything")
        XCTAssertTrue(sends(41, synced: 10, noted: 40))
        XCTAssertTrue(sends(42, synced: 41, noted: 40))
        // Set back on purpose, which lowers both: reading goes on from there.
        XCTAssertTrue(sends(6, synced: 5, noted: 5))
        XCTAssertTrue(sends(0.5, synced: nil, noted: nil))
    }

    func testFinishingAndForcing() {
        let recent = now.addingTimeInterval(-5)
        XCTAssertTrue(policy.shouldSync(percent: 100, lastSyncedPercent: 99.5, lastSyncedAt: recent, now: now))
        XCTAssertTrue(policy.shouldSync(percent: 10.2, lastSyncedPercent: 10, lastSyncedAt: recent, now: now, force: true))
        XCTAssertFalse(policy.shouldSync(percent: 10, lastSyncedPercent: 10, lastSyncedAt: recent, now: now, force: true))
    }
}

final class BrowsingGuardTests: XCTestCase {
    func testPageTurnsAndSmallJumpsCountAsReading() {
        var guardrail = BrowsingGuard()
        XCTAssertTrue(guardrail.record(percent: 40.1, readingPercent: 40, isJump: false))
        XCTAssertTrue(guardrail.record(percent: 41, readingPercent: 40.1, isJump: true))
        XCTAssertFalse(guardrail.isBrowsing)
    }

    func testFarJumpIsBrowsingUntilThreeTurns() {
        var guardrail = BrowsingGuard()
        XCTAssertFalse(guardrail.record(percent: 97, readingPercent: 40, isJump: true))
        XCTAssertFalse(guardrail.record(percent: 97.2, readingPercent: 40, isJump: false))
        XCTAssertFalse(guardrail.record(percent: 97.4, readingPercent: 40, isJump: false))
        XCTAssertTrue(guardrail.record(percent: 97.6, readingPercent: 40, isJump: false))
        XCTAssertFalse(guardrail.isBrowsing)
    }

    func testJumpingBackHomeEndsBrowsing() {
        var guardrail = BrowsingGuard()
        XCTAssertFalse(guardrail.record(percent: 97, readingPercent: 40, isJump: true))
        XCTAssertTrue(guardrail.record(percent: 40, readingPercent: 40, isJump: true))
        XCTAssertFalse(guardrail.isBrowsing)
    }
}

final class ComicBrowsingGuardTests: XCTestCase {
    /// In a 24-page issue one page is over four points, so the books' two points would call a
    /// tap on the page after next a peek.
    func testTwoPagesOnIsStillReadingInAShortComic() {
        func percent(_ page: Int) -> Double { ComicLayout.percent(page: page, pageCount: 24) }
        var guardrail = BrowsingGuard.comic(pageCount: 24)
        XCTAssertTrue(guardrail.record(percent: percent(12), readingPercent: percent(10), isJump: true))
        XCTAssertFalse(guardrail.record(percent: percent(13), readingPercent: percent(10), isJump: true))
    }

    func testALongComicUsesTheBooksDistance() {
        XCTAssertEqual(BrowsingGuard.comic(pageCount: 400), BrowsingGuard())
        XCTAssertEqual(BrowsingGuard.comic(pageCount: 0), BrowsingGuard())
    }
}

final class PaceTrackerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testLearnsSecondsPerPositionFromPageTurns() {
        var pace = PaceTracker()
        XCTAssertNil(pace.secondsPerPosition)
        pace.record(position: 10, at: t0)
        pace.record(position: 11, at: t0.addingTimeInterval(60))
        XCTAssertEqual(pace.secondsPerPosition, 60)
        pace.record(position: 12, at: t0.addingTimeInterval(100)) // 40s page
        XCTAssertEqual(pace.secondsPerPosition!, 50, accuracy: 0.001) // early samples weigh 0.5
        XCTAssertEqual(pace.timeLeft(positions: 10)!, 500, accuracy: 0.001)
    }

    func testIgnoresJumpsPausesAndFlipping() {
        var pace = PaceTracker(secondsPerPosition: 60)
        pace.record(position: 10, at: t0)
        pace.record(position: 40, at: t0.addingTimeInterval(60)) // jumped via contents
        XCTAssertEqual(pace.secondsPerPosition, 60)
        pace.record(position: 41, at: t0.addingTimeInterval(60 + 3600)) // came back an hour later
        XCTAssertEqual(pace.secondsPerPosition, 60)
        pace.record(position: 42, at: t0.addingTimeInterval(60 + 3600 + 1)) // flipped past a page
        XCTAssertEqual(pace.secondsPerPosition, 60)
        pace.record(position: 40, at: t0.addingTimeInterval(60 + 3600 + 30)) // went backwards
        XCTAssertEqual(pace.secondsPerPosition, 60)
    }

    /// Connor's Duo, 2026-12-30: 3h 43m left in portrait and 13h 24m in landscape, on one page.
    func testTurningThePhoneKeepsTheTimeLeft() {
        var pace = PaceTracker()
        pace.record(position: 0, perPage: 1200, at: t0)
        XCTAssertTrue(pace.record(position: 1200, perPage: 1200, at: t0.addingTimeInterval(60)))
        XCTAssertEqual(pace.timeLeft(positions: 12000)!, 600, accuracy: 0.001)
        // Laid out again with half the text on a page: the same place, so the same time.
        XCTAssertFalse(pace.record(position: 1200, perPage: 600, at: t0.addingTimeInterval(80)))
        XCTAssertEqual(pace.timeLeft(positions: 12000)!, 600, accuracy: 0.001)
        // Read on at the same speed, a smaller page at a time, then two at once.
        XCTAssertTrue(pace.record(position: 1800, perPage: 600, at: t0.addingTimeInterval(90)))
        XCTAssertTrue(pace.record(position: 3000, perPage: 600, at: t0.addingTimeInterval(150)))
        XCTAssertEqual(pace.timeLeft(positions: 12000)!, 600, accuracy: 0.001)
    }

    func testTextIsJudgedByThePage() {
        var pace = PaceTracker(secondsPerPosition: 0.05)
        pace.record(position: 0, perPage: 1000, at: t0)
        XCTAssertFalse(pace.record(position: 1000, perPage: 1000, at: t0.addingTimeInterval(4)), "flicked past")
        XCTAssertFalse(pace.record(position: 6000, perPage: 1000, at: t0.addingTimeInterval(64)), "jumped")
        XCTAssertTrue(pace.record(position: 6100, perPage: 1000, at: t0.addingTimeInterval(94)), "a chapter's last lines")
        XCTAssertEqual(pace.secondsPerPosition, 0.05, "too little text to tell the pace by")
    }

    func testTimeLeftWithoutPace() {
        let pace = PaceTracker()
        XCTAssertNil(pace.timeLeft(positions: 5))
        XCTAssertEqual(pace.timeLeft(positions: 0), 0)
    }

    func testDescribe() {
        XCTAssertEqual(PaceTracker.describe(20), "less than a minute")
        XCTAssertEqual(PaceTracker.describe(12 * 60), "12 min")
        XCTAssertEqual(PaceTracker.describe(80 * 60), "1h 20m")
        XCTAssertEqual(PaceTracker.describe(120 * 60), "2h")
    }
}

final class ReadingSessionSummaryTests: XCTestCase {
    private func session(start: Date, minutes: Double, from: Double, to: Double) -> ReadingSession {
        ReadingSession(id: UUID(), bookId: UUID(), startedAt: start, endedAt: start.addingTimeInterval(minutes * 60), startPercent: from, endPercent: to)
    }

    /// A paused audiobook isn't reading time.
    func testPausesDoNotCount() {
        let start = Date(timeIntervalSince1970: 1_765_000_000)
        func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
        var sitting = session(start: start, minutes: 0, from: 10, to: 10)
        sitting.goesOn(to: at(5), percent: 11, paused: 0)
        XCTAssertNil(sitting.paused)
        sitting.goesOn(to: at(14), percent: 12, paused: 8 * 60)
        XCTAssertEqual(sitting.seconds, 6 * 60)
        var other = sitting
        sitting.ends(at: at(24), lastActivity: at(14), percent: 12, paused: 9 * 60)
        XCTAssertEqual(sitting.seconds, 7 * 60, "the minute they listened, not the wait")
        other.ends(at: at(44), lastActivity: at(14), percent: 12, paused: 0)
        XCTAssertEqual(other.seconds, 11 * 60, "at most five minutes on a page")
    }

    /// Sittings saved by earlier versions have no pauses in them.
    func testReadsSittingsWithoutPauses() throws {
        let json = #"{"id":"6B29FC40-CA47-1067-B31D-00DD010662DA","bookId":"6B29FC40-CA47-1067-B31D-00DD010662DB","startedAt":0,"endedAt":600,"startPercent":1,"endPercent":2}"#
        let sitting = try JSONDecoder().decode(ReadingSession.self, from: Data(json.utf8))
        XCTAssertEqual(sitting.seconds, 600)
    }

    func testTotalsAndDaily() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_765_000_000) // 2025-12-06 06:26:40 UTC
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let sessions = [
            session(start: today.addingTimeInterval(3600), minutes: 20, from: 10, to: 14),
            session(start: yesterday.addingTimeInterval(3600), minutes: 45, from: 0, to: 10),
            session(start: calendar.date(byAdding: .day, value: -10, to: today)!, minutes: 60, from: 0, to: 5),
        ]
        let todayTotals = ReadingSessionSummary.totals(sessions, from: today)
        XCTAssertEqual(todayTotals.seconds, 1200)
        XCTAssertEqual(todayTotals.sessions, 1)
        XCTAssertEqual(todayTotals.percent, 4)

        let week = ReadingSessionSummary.totals(sessions, from: calendar.date(byAdding: .day, value: -6, to: today)!)
        XCTAssertEqual(week.seconds, 3900)
        XCTAssertEqual(week.sessions, 2)

        let daily = ReadingSessionSummary.daily(sessions, days: 7, now: now, calendar: calendar)
        XCTAssertEqual(daily.count, 7)
        XCTAssertEqual(daily.last?.seconds, 1200)
        XCTAssertEqual(daily[5].seconds, 2700)
        XCTAssertEqual(daily.first?.seconds, 0)
    }
}
