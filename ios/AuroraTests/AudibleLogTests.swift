import XCTest
@testable import Aurora

/// The "Log Audible Screenshot" Shortcuts action: placing a player screenshot in the right book.
final class AudibleLogTests: XCTestCase {
    // A 10-hour audiobook with chapter times (as Audnexus gives them).
    private let audio = Chapters.Lists(
        audio: [
            .init(title: "Opening Credits", startSeconds: 0),
            .init(title: "Chapter 1", startSeconds: 120),
            .init(title: "Chapter 2", startSeconds: 14000),
            .init(title: "Chapter 3", startSeconds: 30000),
        ],
        audioSeconds: 36000
    )
    // An ebook's chapter list only: no audio times, no length.
    private let textOnly = Chapters.Lists(text: [
        .init(title: "Chapter 1", startPercent: 0),
        .init(title: "Chapter 2", startPercent: 50),
    ])

    // Audible's player as Vision reads it (see PlayerScreenshotTests): chapter, times, time left.
    private let player = "9:41\n≡: Chapter 2\n10:00 5h 0m left -30:00\n1.0×"

    private func book(_ n: Int, percent: Double, total: Int? = nil, audiobook: Bool = true, lists: Chapters.Lists) -> AudibleLog.Book {
        AudibleLog.Book(id: UUID(uuidString: "00000000-0000-4000-8000-00000000000\(n)")!, percent: percent,
                        totalSeconds: total, isAudiobook: audiobook,
                        chapters: Chapters.merge(lists), audioSeconds: lists.audioSeconds)
    }

    func testTimeLeftPlacesTheBookWhenItsLengthIsKnown() {
        let (reading, place) = AudibleLog.place(text: player, in: book(1, percent: 40, lists: audio))
        XCTAssertTrue(AudibleLog.isPlayer(reading))
        XCTAssertEqual(place?.positionSeconds, 18000)
        XCTAssertEqual(place?.totalSeconds, 36000)
        XCTAssertEqual(place?.percent ?? 0, 50, accuracy: 0.01)
        XCTAssertEqual(place?.chapter, "Chapter 2")
        XCTAssertEqual(place?.byChapter, false)
    }

    func testListeningSpeedScalesTheTimeLeft() {
        let fast = "Chapter 2\n10:00 2h 30m left -30:00\n2.0×"
        let place = AudibleLog.place(text: fast, in: book(1, percent: 40, lists: audio)).place
        XCTAssertEqual(place?.positionSeconds, 18000)
        XCTAssertEqual(place?.speed, 2, "saved with the log, for pages an hour")
    }

    func testWithoutALengthTheChapterAndTimeInItPlaceIt() {
        let place = AudibleLog.place(text: player, in: book(1, percent: 40, lists: textOnly)).place
        // 10:00 into a 40-minute chapter that runs from 50% to 100%.
        XCTAssertEqual(place?.percent ?? 0, 62.5, accuracy: 0.01)
        XCTAssertEqual(place?.byChapter, true)
        XCTAssertNil(place?.positionSeconds)
    }

    func testOtherPicturesAreSkipped() {
        let message = "Messages\nAre we still on for 6:30?\nSee you there"
        XCTAssertEqual(AudibleLog.decide(text: message, books: [book(1, percent: 10, lists: audio)]), .notPlayer)
    }

    func testAPlayerThatCantBePlacedSaysSo() {
        let unknown = book(1, percent: 10, lists: Chapters.Lists())
        XCTAssertEqual(AudibleLog.decide(text: player, books: [unknown]), .cantPlace(chapter: "Chapter 2"))
    }

    func testTheAudiobookWhoseChaptersMatchIsPicked() {
        let listening = book(1, percent: 45, lists: audio)
        let paper = book(2, percent: 48, total: 36000, audiobook: false, lists: Chapters.Lists())
        guard case .log(let id, let place) = AudibleLog.decide(text: player, books: [paper, listening]) else {
            return XCTFail("expected a log")
        }
        XCTAssertEqual(id, listening.id)
        XCTAssertEqual(place.percent, 50, accuracy: 0.01)
    }

    func testOpeningAudibleAgainWithoutListeningLogsNothing() {
        let listening = book(1, percent: 50, lists: audio)
        guard case .alreadyThere = AudibleLog.decide(text: player, books: [listening]) else {
            return XCTFail("expected already there")
        }
    }

    func testAStepBackIsSavedForTheOnlyBookButNotWhenOthersFit() {
        let listening = book(1, percent: 80, lists: audio)
        guard case .log = AudibleLog.decide(text: player, books: [listening]) else { return XCTFail("one book: log it") }
        let other = book(2, percent: 10, total: 36000, lists: Chapters.Lists())
        guard case .wentBack(let id, _) = AudibleLog.decide(text: player, books: [listening, other]) else {
            return XCTFail("expected went back")
        }
        XCTAssertEqual(id, listening.id)
    }

    func testTwoBooksThatFitEquallyAreNotGuessed() {
        let a = book(1, percent: 49, total: 36000, lists: Chapters.Lists())
        let b = book(2, percent: 49.5, total: 36000, lists: Chapters.Lists())
        guard case .unsure(let ids) = AudibleLog.decide(text: player, books: [a, b]) else { return XCTFail("expected unsure") }
        XCTAssertEqual(Set(ids), [a.id, b.id])
    }

    func testSummaryRoundsThePercentDown() {
        let place = AudibleLog.Place(percent: 62.9, positionSeconds: nil, totalSeconds: nil, chapter: "Chapter 2", byChapter: true)
        XCTAssertEqual(AudibleLog.summary(place), "Chapter 2 · 62%")
    }

    // MARK: - "Listening to …?" on Home

    private func entries(lastActive: String?) throws -> [ShelfEntry] {
        let active = lastActive.map { "\"\($0)\"" } ?? "null"
        let json = """
        [{"id":"7C9E6679-7425-40DE-944B-E07FC1F90AE7","book_id":"0A1B2C3D-0000-4000-8000-000000000001","status":"reading",
          "format":"audiobook","progress_percent":42.5,"total_pages":null,"total_seconds":36000,"rating":null,"review":null,
          "review_has_spoilers":false,"moods":[],"pace":null,"finished_on":null,"spoiler_shield":true,
          "updated_at":"2026-12-12T20:00:00Z","last_active_at":\(active),"cover_url":null,
          "book":{"id":"0A1B2C3D-0000-4000-8000-000000000001","title":"Piranesi","authors":["Susanna Clarke"],
                  "cover_url":null,"isbn13":null}}]
        """
        return try JSONDecoder().decode([ShelfEntry].self, from: Data(json.utf8))
    }

    func testNudgeAsksAboutTheAudiobookWhileSomethingPlays() throws {
        let now = ISO8601.parse("2026-12-15T07:00:00Z")!
        let reading = try entries(lastActive: "2026-12-15T05:00:00Z")
        XCTAssertEqual(ListeningNudge.entry(reading: reading, otherAudioPlaying: true, enabled: true, hiddenUntil: .distantPast, now: now)?.book.title, "Piranesi")
        XCTAssertNil(ListeningNudge.entry(reading: reading, otherAudioPlaying: false, enabled: true, hiddenUntil: .distantPast, now: now))
        XCTAssertNil(ListeningNudge.entry(reading: reading, otherAudioPlaying: true, enabled: true, hiddenUntil: now.addingTimeInterval(60), now: now))
    }

    func testNudgeStaysOffAfterDontShowAgain() throws {
        // Months later, with the "Not now" pause long over.
        let now = ISO8601.parse("2027-06-01T07:00:00Z")!
        let reading = try entries(lastActive: "2026-12-15T05:00:00Z")
        XCTAssertNil(ListeningNudge.entry(reading: reading, otherAudioPlaying: true, enabled: false, hiddenUntil: .distantPast, now: now))
        XCTAssertNotNil(ListeningNudge.entry(reading: reading, otherAudioPlaying: true, enabled: true, hiddenUntil: .distantPast, now: now))
    }

    func testNudgeStaysQuietRightAfterALog() throws {
        let now = ISO8601.parse("2026-12-15T07:00:00Z")!
        let reading = try entries(lastActive: "2026-12-15T06:55:00Z")
        XCTAssertNil(ListeningNudge.entry(reading: reading, otherAudioPlaying: true, enabled: true, hiddenUntil: .distantPast, now: now))
    }
}
