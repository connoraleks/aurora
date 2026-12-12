import XCTest
@testable import Aurora

final class ChaptersTests: XCTestCase {
    // A 10-hour audiobook with credits, and a text list with a prologue (same as the web tests).
    private let lists = Chapters.Lists(
        text: [
            .init(title: "Prologue", startPercent: 0),
            .init(title: "Chapter 1", startPercent: 5),
            .init(title: "Chapter 2", startPercent: 40),
            .init(title: "Chapter 3", startPercent: 80),
        ],
        audio: [
            .init(title: "Opening Credits", startSeconds: 0),
            .init(title: "Prologue", startSeconds: 120),
            .init(title: "Chapter 1", startSeconds: 2000),
            .init(title: "Chapter 2", startSeconds: 14000),
            .init(title: "Chapter 3", startSeconds: 30000),
            .init(title: "End Credits", startSeconds: 35900),
        ],
        audioSeconds: 36000
    )

    func testKeysMatchCommonSpellings() {
        for title in ["Chapter 12", "CHAPTER TWELVE", "12", "12. The Storm", "Chapter 12: The Storm", "Ch. 12", "Chapter XII", "Twelve"] {
            XCTAssertEqual(Chapters.key(title), "ch:12", title)
        }
        XCTAssertEqual(Chapters.key("Chapter Twenty-One"), "ch:21")
        XCTAssertEqual(Chapters.key("Opening Credits"), "opening credits")
    }

    func testMergeAttachesAudioTimes() {
        let chapters = Chapters.merge(lists)
        XCTAssertEqual(chapters.map(\.title), ["Prologue", "Chapter 1", "Chapter 2", "Chapter 3"])
        XCTAssertEqual(chapters[1].audioStart, 2000)
        XCTAssertEqual(chapters[1].audioEnd, 14000)
        XCTAssertEqual(chapters[3].endPercent, 100)
        XCTAssertEqual(Chapters.merge(.init(text: [], audio: lists.audio, audioSeconds: 36000)).count, 6)
    }

    func testConversions() {
        let chapters = Chapters.merge(lists)
        XCTAssertEqual(Chapters.percent(fromAudio: 22000, total: 36000, chapters: chapters), 60)
        XCTAssertEqual(Chapters.audio(fromPercent: 60, total: 36000, chapters: chapters), 22000)
        XCTAssertEqual(Chapters.percent(in: chapters[2], time: .elapsed(8000)), 60)
        XCTAssertEqual(Chapters.percent(in: chapters[2], time: .left(8000)), 60)
        XCTAssertTrue(Chapters.sameAudioEdition(book: 36000, listener: 36500))
        XCTAssertFalse(Chapters.sameAudioEdition(book: 36000, listener: 42000))
    }

    func testReadsAPlayerScreenshot() {
        let chapters = Chapters.merge(lists)
        let text = ["9:41", "Project Hail Mary", "Chapter 2", "14:03", "-1:02:41", "8h 3m left (1.5x)"].joined(separator: "\n")
        let reading = PlayerScreenshot.read(text, chapters: chapters)
        XCTAssertEqual(reading.chapterIndex, 2)
        XCTAssertEqual(reading.chapterElapsed, 843)
        XCTAssertEqual(reading.chapterLeft, 3761)
        XCTAssertEqual(reading.bookLeft, 8 * 3600 + 3 * 60)
        XCTAssertEqual(reading.speed, 1.5)
        XCTAssertEqual(PlayerScreenshot.audioPosition(reading, chapters: chapters, totalSeconds: nil), 14843)
    }

    func testReadsAudiblesCurrentPlayer() {
        // Status bar battery "50" above, a list icon before the chapter, "- 22:09" with a space.
        let numbered = Chapters.merge(.init(text: (0 ..< 60).map { .init(title: String($0 + 1), startPercent: Double($0) * 100 / 60) }))
        let text = ["3:12", "50", "≡: Chapter 52", "Listen log", "02:06", "8h 7m left", "- 22:09", "1.0x"].joined(separator: "\n")
        let r = PlayerScreenshot.read(text, chapters: numbered)
        XCTAssertEqual(r.chapterIndex, 51)
        XCTAssertEqual(r.chapterElapsed, 126)
        XCTAssertEqual(r.chapterLeft, 22 * 60 + 9)
        XCTAssertEqual(r.bookLeft, 8 * 3600 + 7 * 60)
    }

    func testDurations() {
        XCTAssertEqual(LogProgressSheet.duration("6:12"), 6 * 3600 + 12 * 60)
        XCTAssertEqual(LogProgressSheet.duration("6h 12m"), 6 * 3600 + 12 * 60)
        XCTAssertEqual(LogProgressSheet.duration("45m"), 45 * 60)
        XCTAssertEqual(LogProgressSheet.clock("14:03"), 843)
        XCTAssertEqual(LogProgressSheet.clock("-1:02:41"), 3761)
        XCTAssertNil(LogProgressSheet.duration("soon"))
    }
}
