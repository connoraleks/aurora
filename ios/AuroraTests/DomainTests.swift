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
        XCTAssertTrue(policy.shouldSync(percent: 9, lastSyncedPercent: 10, lastSyncedAt: recent, now: now))
        let old = now.addingTimeInterval(-300)
        XCTAssertTrue(policy.shouldSync(percent: 10.5, lastSyncedPercent: 10, lastSyncedAt: old, now: now))
    }

    func testFinishingAndForcing() {
        let recent = now.addingTimeInterval(-5)
        XCTAssertTrue(policy.shouldSync(percent: 100, lastSyncedPercent: 99.5, lastSyncedAt: recent, now: now))
        XCTAssertTrue(policy.shouldSync(percent: 10.2, lastSyncedPercent: 10, lastSyncedAt: recent, now: now, force: true))
        XCTAssertFalse(policy.shouldSync(percent: 10, lastSyncedPercent: 10, lastSyncedAt: recent, now: now, force: true))
    }
}
