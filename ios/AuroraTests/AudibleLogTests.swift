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
    // 4,000 s into Chapter 2 with 12,000 s to go: its 16,000 s, and 5 h left in the book.
    private let player = "9:41\n≡: Chapter 2\n1:06:40 5h 0m left -3:20:00\n1.0×"

    private func book(_ n: Int, _ title: String = "", by author: String = "", percent: Double, total: Int? = nil,
                      audiobook: Bool = true, lists: Chapters.Lists) -> AudibleLog.Book {
        AudibleLog.Book(id: UUID(uuidString: "00000000-0000-4000-8000-00000000000\(n)")!, title: title, authors: [author], percent: percent,
                        totalSeconds: total, isAudiobook: audiobook,
                        chapters: Chapters.merge(lists), audioSeconds: lists.audioSeconds)
    }

    /// The same chapters' names with every length changed: another book with a "Chapter 2".
    private func otherAudio(_ shift: Int) -> Chapters.Lists {
        var lists = audio
        for i in lists.audio.indices { lists.audio[i].startSeconds += i * shift }
        return lists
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
        let fast = "Chapter 2\n1:06:40 2h 30m left -3:20:00\n2.0×"
        let place = AudibleLog.place(text: fast, in: book(1, percent: 40, lists: audio)).place
        XCTAssertEqual(place?.positionSeconds, 18000)
        XCTAssertEqual(place?.speed, 2, "saved with the log, for pages an hour")
    }

    func testWithoutALengthTheChapterAndTimeInItPlaceIt() {
        let place = AudibleLog.place(text: player, in: book(1, percent: 40, lists: textOnly)).place
        // A quarter into a chapter that runs from 50% to 100%.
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

    // MARK: - Which book

    private func logged(_ text: String, _ books: [AudibleLog.Book], file: StaticString = #filePath, line: UInt = #line) -> UUID? {
        guard case .log(let id, _) = AudibleLog.decide(text: text, books: books) else { return nil }
        return id
    }

    private func asked(_ text: String, _ books: [AudibleLog.Book]) -> [UUID]? {
        guard case .which(let choices) = AudibleLog.decide(text: text, books: books) else { return nil }
        return choices.map(\.id)
    }

    func testTheChaptersLengthAndTheTimeLeftPickTheBook() {
        let right = book(1, percent: 45, lists: audio)
        // Closer to where that book is, and it has a Chapter 2 as well.
        let wrong = book(2, percent: 49.9, lists: otherAudio(200))
        XCTAssertEqual(logged(player, [wrong, right]), right.id)
    }

    func testAChapterASecondOrTwoOffStillFits() {
        let right = book(1, percent: 45, lists: audio)
        let other = book(2, percent: 49, lists: otherAudio(200))
        XCTAssertEqual(logged("Chapter 2\n1:06:42 4h 59m left -3:20:00\n1.0×", [other, right]), right.id)
    }

    /// Audible divides the book's time left by the speed, and not the chapter's times.
    func testTheNumbersFitAtAnySpeed() {
        let right = book(1, percent: 45, lists: audio)
        let other = book(2, percent: 49, lists: otherAudio(200))
        XCTAssertEqual(logged("Chapter 2\n1:06:40 2h 30m left -3:20:00\n2.0×", [other, right]), right.id)
    }

    /// The same length on a chapter with another name, or elsewhere in the book, is chance.
    func testTheNumbersMustFitThatChapterAtThatPlace() {
        let a = book(1, percent: 45, lists: audio), b = book(2, percent: 45, lists: otherAudio(200))
        XCTAssertNotNil(asked("Chapter 3\n1:06:40 5h 0m left -3:20:00\n1.0×", [a, b]))
        XCTAssertNotNil(asked("Chapter 2\n1:06:40 7h 0m left -3:20:00\n1.0×", [a, b]))
    }

    /// The title comes second, as when your narrator isn't the one the chapter times come from.
    func testWithoutFittingNumbersTheTitlePicksTheBook() {
        let stoner = book(1, "Stoner", by: "John Williams", percent: 30, lists: otherAudio(300))
        let other = book(2, "Golden Son", by: "Pierce Brown", percent: 49, lists: otherAudio(200))
        XCTAssertEqual(logged("STONER\nJOHN WILLIAMS\n" + player, [other, stoner]), stoner.id)
    }

    func testTwoTitlesOnTheScreenAreNotGuessed() {
        let a = book(1, "Stoner", by: "John Williams", percent: 30, lists: otherAudio(300))
        let b = book(2, "Golden Son", by: "Pierce Brown", percent: 49, lists: otherAudio(200))
        XCTAssertEqual(asked("STONER\nJOHN WILLIAMS\nGOLDEN SON\nPIERCE BROWN\n" + player, [a, b]).map(Set.init), [a.id, b.id])
    }

    /// "Chapter 2" used to be enough, which saved Stoner's place to Wizard and Glass.
    func testAChaptersNameAloneNeverSaves() {
        let named = book(1, percent: 45, lists: otherAudio(200))
        let unnamed = book(2, percent: 48, total: 36000, audiobook: false, lists: Chapters.Lists())
        XCTAssertEqual(asked(player, [unnamed, named]), [named.id, unnamed.id], "the likelier book first")
    }

    func testAskingLeavesOutBooksItCantPlace() {
        let a = book(1, percent: 45, lists: otherAudio(200)), b = book(2, percent: 45, lists: otherAudio(300))
        let nothing = book(3, percent: 10, lists: Chapters.Lists())
        XCTAssertEqual(asked(player, [nothing, a, b]).map(Set.init), [a.id, b.id])
    }

    func testEachChoiceSaysWhereItWouldPutYou() {
        let a = book(1, percent: 45, lists: otherAudio(200)), b = book(2, percent: 45, lists: otherAudio(300))
        guard case .which(let choices) = AudibleLog.decide(text: player, books: [a, b]) else { return XCTFail("expected a question") }
        XCTAssertEqual(choices.map { Percent.text($0.place.percent) }, ["50%", "50%"])
    }

    // MARK: The only book being read

    func testTheOnlyAudiobookIsSavedWhenNothingSpeaksAgainstIt() {
        let only = book(1, percent: 40, total: 36000, lists: Chapters.Lists())
        XCTAssertEqual(logged(player, [only]), only.id)
    }

    func testTheOnlyAudiobookIsAskedAboutWhenItsChaptersDontFit() {
        let only = book(1, percent: 40, lists: otherAudio(200))
        XCTAssertEqual(asked(player, [only]), [only.id])
    }

    func testTheOnlyBookIsAskedAboutWhenItIsOnPaper() {
        let only = book(1, percent: 40, total: 36000, audiobook: false, lists: Chapters.Lists())
        XCTAssertEqual(asked(player, [only]), [only.id])
    }

    // MARK: Where you already are

    func testOpeningAudibleAgainWithoutListeningLogsNothing() {
        let listening = book(1, percent: 50, lists: audio)
        guard case .alreadyThere = AudibleLog.decide(text: player, books: [listening]) else {
            return XCTFail("expected already there")
        }
    }

    func testAnEarlierPlaceAsksFirstWithOneBookOrMore() {
        let listening = book(1, percent: 80, lists: audio)
        let other = book(2, percent: 10, total: 36000, lists: Chapters.Lists())
        for books in [[listening], [listening, other]] {
            guard case .wentBack(let id, let place) = AudibleLog.decide(text: player, books: books) else {
                return XCTFail("expected went back")
            }
            XCTAssertEqual(id, listening.id)
            XCTAssertEqual(place.percent, 50, accuracy: 0.01)
        }
    }

    func testAMinuteOrTwoBackIsNotAskedAbout() {
        let listening = book(1, percent: 50.5, lists: audio)
        XCTAssertEqual(logged(player, [listening]), listening.id)
    }

    /// After "Which book?", the one you tapped follows the same rules.
    func testTheBookYouPickIsTreatedLikeOneItFound() {
        let place = AudibleLog.Place(percent: 15, positionSeconds: nil, totalSeconds: nil, chapter: "Chapter 2", byChapter: true)
        XCTAssertEqual(AudibleLog.settle(place, in: book(1, percent: 10, lists: audio)), .log(book(1, percent: 10, lists: audio).id, place))
        XCTAssertEqual(AudibleLog.settle(place, in: book(1, percent: 33, lists: audio)), .wentBack(book(1, percent: 33, lists: audio).id, place))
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
