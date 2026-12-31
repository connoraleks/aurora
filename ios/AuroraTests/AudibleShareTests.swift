import XCTest
@testable import Aurora

/// Book Worms in the Share sheet: a shared Audible player screenshot placed from the widget
/// snapshot alone (AudibleShare), and the log it saves.
final class AudibleShareTests: XCTestCase {
    // A 10-hour audiobook with chapter times, as the app's chapter lists give them.
    private let lists = Chapters.Lists(
        audio: [
            .init(title: "Opening Credits", startSeconds: 0),
            .init(title: "Chapter 1", startSeconds: 120),
            .init(title: "Chapter 2", startSeconds: 14000),
            .init(title: "Chapter 3", startSeconds: 30000),
        ],
        audioSeconds: 36000
    )
    // Audible's player as Vision reads it: chapter, time in, time left in the book, chapter time left.
    private let player = "9:41\n≡: Chapter 2\n10:00 5h 0m left -30:00\n1.0×"

    /// What the app writes to the snapshot for this book (WidgetSync.chapterMarks).
    private var marks: [WidgetSnapshot.ChapterMark] { marks(of: lists) }

    private func marks(of lists: Chapters.Lists) -> [WidgetSnapshot.ChapterMark] {
        Chapters.merge(lists).map {
            .init(title: $0.title, start: $0.startPercent, end: $0.endPercent, audioStart: $0.audioStart, audioEnd: $0.audioEnd)
        }
    }

    private func book(_ title: String, percent: Double, format: String = "audiobook", chapters: Bool = true) -> WidgetSnapshot.Book {
        var b = WidgetSnapshot.Book(id: UUID(), bookId: UUID(), title: title, authors: [], percent: percent,
                                    remaining: "5h left", finishText: nil, coverFile: nil)
        b.format = format
        b.pageCount = 400
        if chapters {
            b.chapters = marks
            b.audioSeconds = 36000
        }
        return b
    }

    func testTheSnapshotsMarksGiveBackTheSameChapters() {
        XCTAssertEqual(AudibleLog.Book(snapshot: book("Listening", percent: 45)).chapters, Chapters.merge(lists))
    }

    /// Only the Dedication is in both of this book's lists: the ebook names its chapters, the
    /// audiobook numbers them. It lasts 40 seconds, and nothing after it may be placed in it.
    /// (Stoner, 2026-12-30: 4h 5m in was saved as 2.83%, "Dedication".)
    func testAChapterThatMatchesAloneDoesNotSwallowTheRestOfTheBook() {
        let mixed = Chapters.Lists(
            text: [
                .init(title: "Introduction", startPercent: 0.317),
                .init(title: "Dedication", startPercent: 2.785),
                .init(title: "The Farm", startPercent: 2.889),
                .init(title: "The University", startPercent: 38.148),
            ],
            audio: [
                .init(title: "Opening Credits", startSeconds: 0),
                .init(title: "Dedication", startSeconds: 11),
                .init(title: "Chapter 1", startSeconds: 51),
                .init(title: "Chapter 2", startSeconds: 14484),
            ],
            audioSeconds: 35194
        )
        var stoner = book("Stoner", percent: 32.42, chapters: false)
        stoner.chapters = marks(of: mixed)
        stoner.audioSeconds = 35194
        stoner.totalSeconds = 35160
        XCTAssertEqual(AudibleLog.Book(snapshot: stoner).chapters, Chapters.merge(mixed))

        let snapshot = WidgetSnapshot(reading: [stoner], goal: nil, streak: nil, updatedAt: .distantPast)
        let screen = "9:41\n≡: Chapter 2\n03:36 5h 41m left -22:44\n1.0×"
        guard case .log(_, let place) = AudibleShare.plan(text: screen, snapshot: snapshot) else {
            return XCTFail("expected a log")
        }
        XCTAssertEqual(place.positionSeconds, 14700)
        XCTAssertEqual(place.percent, 41.81, accuracy: 0.01)
        XCTAssertEqual(place.chapter, "The University")
    }

    func testAScreenshotIsPlacedInTheBookYoureListeningTo() {
        let paper = book("Paper", percent: 48, format: "physical", chapters: false)
        let listening = book("Listening", percent: 45)
        let snapshot = WidgetSnapshot(reading: [paper, listening], goal: nil, streak: nil, updatedAt: .distantPast)
        guard case .log(let id, let place) = AudibleShare.plan(text: player, snapshot: snapshot) else {
            return XCTFail("expected a log")
        }
        XCTAssertEqual(id, listening.id)
        XCTAssertEqual(place.percent, 50, accuracy: 0.01)
        XCTAssertEqual(place.positionSeconds, 18000)
        XCTAssertEqual(place.chapter, "Chapter 2")
    }

    func testOtherPicturesSaySoWithoutTouchingTheSnapshot() {
        guard case .show(let result) = AudibleShare.plan(text: "Messages\nSee you at 6:30", snapshot: nil) else {
            return XCTFail("expected a message")
        }
        XCTAssertEqual(result.kind, .problem)
        XCTAssertEqual(result.title, "That isn't Audible's player")
    }

    func testWithoutASnapshotItAsksToOpenTheApp() {
        guard case .show(let result) = AudibleShare.plan(text: player, snapshot: nil) else {
            return XCTFail("expected a message")
        }
        XCTAssertEqual(result.title, "Open Book Worms first")
    }

    func testTheLogMovesTheBookAndKeepsTheChapter() {
        let other = book("Other", percent: 10, chapters: false)
        let listening = book("Listening", percent: 45)
        var snapshot = WidgetSnapshot(reading: [other, listening], goal: nil, streak: nil, updatedAt: .distantPast)
        let place = AudibleLog.Place(percent: 50, positionSeconds: 18000, totalSeconds: 36000, chapter: "Chapter 2", byChapter: false, speed: 1.2)
        let now = Date(timeIntervalSince1970: 1_800_000_000.7)
        let log = AudibleShare.apply(place, to: listening.id, in: &snapshot, now: now)
        XCTAssertEqual(log?.shelfEntryId, listening.id)
        XCTAssertEqual(log?.format, "audiobook")
        XCTAssertEqual(log?.percent, 50)
        XCTAssertEqual(log?.positionSeconds, 18000)
        XCTAssertEqual(log?.chapterLabel, "Chapter 2")
        XCTAssertEqual(log?.speed, 1.2)
        // Whole seconds, so the save can be found again by its time.
        XCTAssertEqual(log?.createdAt, Date(timeIntervalSince1970: 1_800_000_000))
        // The book moves to the front at its new place, with its stale "time left" dropped.
        XCTAssertEqual(snapshot.reading.first?.id, listening.id)
        XCTAssertEqual(snapshot.reading.first?.percent, 50)
        XCTAssertNil(snapshot.reading.first?.remaining)
        // Listening today counts toward the streak.
        XCTAssertEqual(snapshot.streak?.current, 1)
    }

    func testTheSavedMessageSaysWhenItsWaitingForTheApp() {
        let place = AudibleLog.Place(percent: 75.9, positionSeconds: nil, totalSeconds: nil, chapter: "Chapter 52", byChapter: true)
        let id = UUID()
        XCTAssertEqual(AudibleShare.saved(place, title: "Dune", entryId: id, waiting: false).message, "Saved your place: Chapter 52 · 75%")
        XCTAssertTrue(AudibleShare.saved(place, title: "Dune", entryId: id, waiting: true).message.hasPrefix("Saved on this phone: Chapter 52 · 75%."))
    }
}
