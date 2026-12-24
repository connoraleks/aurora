import XCTest
@testable import Aurora

/// The finish moment: the same cases as src/domain/finish-moment.test.ts.
@MainActor
final class FinishMomentTests: XCTestCase {
    /// The stores this run made, cleared afterwards so nothing is left in the app's settings.
    private var stores: [String] = []

    private func defaults() -> UserDefaults {
        let name = "finish-moment-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        stores.append(name)
        return defaults
    }

    override func tearDown() {
        for name in stores { UserDefaults.standard.removePersistentDomain(forName: name) }
        stores = []
        super.tearDown()
    }

    func testIsAStampUnlessYouPickConfettiOrNothing() {
        XCTAssertEqual(FinishMomentStyle.standard, .stamp)
        XCTAssertEqual(FinishMomentStyle.parse("confetti"), .confetti)
        XCTAssertEqual(FinishMomentStyle.parse("none"), .nothing)
        XCTAssertEqual(FinishMomentStyle.parse("fireworks"), .stamp)
        XCTAssertEqual(FinishMomentStyle.parse(nil), .stamp)
        XCTAssertEqual(FinishMomentStyle.allCases.map(\.rawValue), ["stamp", "confetti", "none"])
    }

    func testPlaysForABookFinishedNow() {
        XCTAssertTrue(FinishMoment.plays(style: .stamp, wasStatus: "reading", comicKind: nil))
        XCTAssertTrue(FinishMoment.plays(style: .confetti, wasStatus: "want_to_read", comicKind: "graphic_novel"))
    }

    func testStaysQuietForNothingASingleIssueAndABookAlreadyFinished() {
        XCTAssertFalse(FinishMoment.plays(style: .nothing, wasStatus: "reading", comicKind: nil))
        XCTAssertFalse(FinishMoment.plays(style: .stamp, wasStatus: "reading", comicKind: "issue"))
        XCTAssertFalse(FinishMoment.plays(style: .stamp, wasStatus: "finished", comicKind: nil))
    }

    func testPrintsTheDayOnTheStamp() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!
        XCTAssertEqual(FinishMoment.stampDate(day, calendar: calendar), "DEC 17, 2026")
        let january = calendar.date(from: DateComponents(year: 2027, month: 1, day: 3))!
        XCTAssertEqual(FinishMoment.stampDate(january, calendar: calendar), "JAN 3, 2027")
    }

    func testThrowsTheSameConfettiEveryTimeAcrossTheWholeWidth() {
        let pieces = ConfettiPiece.shower()
        XCTAssertEqual(pieces.count, 36)
        XCTAssertEqual(ConfettiPiece.shower(), pieces)
        XCTAssertLessThan(pieces.map(\.left).min() ?? 100, 10)
        XCTAssertGreaterThan(pieces.map(\.left).max() ?? 0, 90)
        for piece in pieces {
            XCTAssertTrue((0 ... 100).contains(piece.left))
            XCTAssertGreaterThanOrEqual(piece.duration, 1.6)
            XCTAssertLessThanOrEqual(piece.delay + piece.duration, 2.9)
            XCTAssertLessThan(piece.tone, 4)
        }
        // The first piece, as the website draws it (src/domain/finish-moment.test.ts).
        XCTAssertEqual(pieces[0], ConfettiPiece(id: 0, left: 1.2, delay: 0.452, duration: 2.104, drift: 10, turn: 26, size: 9, tone: 0))
        XCTAssertEqual(pieces[35], ConfettiPiece(id: 35, left: 98.8, delay: 0.163, duration: 2.071, drift: -35, turn: 259, size: 6, tone: 3))
    }

    func testRemembersTheChoiceAndTheBuzzOnThisDevice() {
        let store = defaults()
        let moment = FinishMoment(defaults: store)
        XCTAssertEqual(moment.style, .stamp)
        XCTAssertTrue(moment.buzzes)
        moment.store(.confetti)
        moment.buzzes = false
        let again = FinishMoment(defaults: store)
        XCTAssertEqual(again.style, .confetti)
        XCTAssertFalse(again.buzzes)
    }

    func testAPreviewPlaysAndNothingNeverDoes() async throws {
        let moment = FinishMoment(defaults: defaults())
        moment.buzzes = false
        moment.preview(.nothing)
        XCTAssertNil(moment.playing)
        moment.preview(.confetti)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(moment.playing?.style, .confetti)
        XCTAssertFalse(moment.playing?.date.isEmpty ?? true)
    }

    func testABookFinishedInTheReaderWaitsForItToClose() async throws {
        let moment = FinishMoment(defaults: defaults())
        moment.buzzes = false
        moment.readerClosed()
        XCTAssertNil(moment.playing)
        moment.reachedEndInReader()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(moment.playing)
        moment.readerClosed()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(moment.playing?.style, .stamp)
        // Once only.
        moment.readerClosed()
        XCTAssertEqual(moment.playing?.id, 1)
    }

    /// A new achievement's card waits while this is true, from the save until the stamp is gone.
    func testIsPlayingFromTheSaveUntilTheStampIsGone() async throws {
        let moment = FinishMoment(defaults: defaults())
        moment.buzzes = false
        XCTAssertFalse(moment.isPlaying)
        moment.reachedEndInReader()
        XCTAssertFalse(moment.isPlaying)
        moment.readerClosed()
        XCTAssertTrue(moment.isPlaying, "the short wait before the stamp lands counts")
        // A second one takes over; the first ending early doesn't let the card in.
        moment.preview(.stamp)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(moment.isPlaying)
        try await Task.sleep(for: .seconds(FinishMomentStyle.stamp.seconds + 0.5))
        XCTAssertFalse(moment.isPlaying)
        XCTAssertNil(moment.playing)
    }
}
