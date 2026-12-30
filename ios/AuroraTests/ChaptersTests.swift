import CoreGraphics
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

    func testReadsWhatVisionReturnedForThatScreen() {
        // Vision's real boxes for Connor's screenshot: the time left came back as "- 22:0ął".
        let numbered = Chapters.merge(.init(text: (0 ..< 60).map { .init(title: String($0 + 1), startPercent: Double($0) * 100 / 60) }))
        func box(_ t: String, _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> (box: CGRect, text: String) {
            (CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), t)
        }
        let boxes = [
            box("WRITTEN BY", 0.526, 0.841, 0.574, 0.852), box("3:12", 0.858, 0.836, 0.932, 0.856),
            box("MATT DINNIMAN", 0.457, 0.825, 0.575, 0.842), box("50", 0.877, 0.811, 0.911, 0.826),
            box("MASOUERDAÇE", 0.261, 0.612, 0.573, 0.683), box("DUNGEON CRAWLER CARL", 0.310, 0.620, 0.457, 0.636),
            box("=: Chapter 52", 0.082, 0.523, 0.332, 0.552), box("Listen log", 0.555, 0.457, 0.690, 0.478),
            box("- 22:0ął", 0.670, 0.334, 0.753, 0.352), box("02:06", 0.068, 0.334, 0.131, 0.352),
            box("8h 7m left", 0.353, 0.334, 0.467, 0.352), box("1.0×", 0.068, 0.108, 0.137, 0.132),
            box("Speed", 0.067, 0.078, 0.136, 0.095),
        ]
        let text = PlayerScreenshot.lines(from: boxes)
        XCTAssertTrue(text.contains("02:06\t8h 7m left\t- 22:0ął"), text)
        let r = PlayerScreenshot.read(text, chapters: numbered)
        XCTAssertEqual(r.chapterIndex, 51)
        XCTAssertEqual(r.chapterElapsed, 126)
        XCTAssertEqual(r.chapterLeft, 22 * 60 + 5)
        XCTAssertEqual(r.bookLeft, 8 * 3600 + 7 * 60)
        XCTAssertEqual(r.speed, 1)
    }

    func testSpotsGarbledTimes() {
        XCTAssertTrue(PlayerScreenshot.needsCloserLook("- 22:0ął"))
        XCTAssertTrue(PlayerScreenshot.needsCloserLook("02:0"))
        XCTAssertFalse(PlayerScreenshot.needsCloserLook("- 22:09"))
        XCTAssertFalse(PlayerScreenshot.needsCloserLook("02:06"))
        XCTAssertFalse(PlayerScreenshot.needsCloserLook("1:02:41"))
        XCTAssertFalse(PlayerScreenshot.needsCloserLook("8h 7m left"))
        XCTAssertFalse(PlayerScreenshot.needsCloserLook("Chapter 52"))
    }

    func testRereadsTheTimeRowOnTheUnfoldedDuo() {
        // Vision's first pass on the unfolded Duo: "- 22:10" came back as "OLZZ-".
        func box(_ t: String, _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> (box: CGRect, text: String) {
            (CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), t)
        }
        let boxes = [
            box("02:04", 0.032, 0.362, 0.064, 0.380), box("Chapter 52", 0.604, 0.645, 0.708, 0.680),
            box("8h 7m left", 0.432, 0.363, 0.487, 0.380), box("3:37", 0.930, 0.927, 0.970, 0.951),
            box("OLZZ-", 0.847, 0.364, 0.887, 0.382), box("1.0×", 0.097, 0.112, 0.134, 0.138),
        ]
        XCTAssertEqual(PlayerScreenshot.boxesToReread(boxes), [4])
    }

    func testReadsTheDuosUnfoldedLayouts() {
        let numbered = Chapters.merge(.init(text: (0 ..< 60).map { .init(title: String($0 + 1), startPercent: Double($0) * 100 / 60) }))
        let landscape = "3:37\nWRITTEN BY The Butcher's\nJEFF HAYS NARRATED BY Masquerade\nChapter 52\nMASQUERI BUTCHER'S Clips & notes Title details Listen log\n02:04 8h 7m left - 22:10\n30\n1.0×\nSpeed Car Mode Timer + Clip"
        let portrait = "3:38\nWRITTEN BY\nJEFF HAYS\nChapter 52\nClips & notes Title details Listen log\n02:04 8h 7m left - 22:10\n30 30\n1.0×\nSpeed"
        for text in [landscape, portrait] {
            let r = PlayerScreenshot.read(text, chapters: numbered)
            XCTAssertEqual(r.chapterIndex, 51)
            XCTAssertEqual(r.chapterElapsed, 124)
            XCTAssertEqual(r.chapterLeft, 22 * 60 + 10)
            XCTAssertEqual(r.bookLeft, 8 * 3600 + 7 * 60)
            XCTAssertEqual(r.speed, 1)
        }
    }

    // Audible's wide layout as Vision's boxes come back: the cover's words share the chapter's
    // row, and with no minutes left in the hour Audible writes "6h 5s left".
    private let romanChapters = Chapters.merge(.init(
        audio: [
            .init(title: "Chapter XV", startSeconds: 8329), .init(title: "The Gaff", startSeconds: 8767),
            .init(title: "Chapter XVI", startSeconds: 8770), .init(title: "Chapter XVII", startSeconds: 9613),
        ],
        audioSeconds: 30525
    ))
    private var wideLayout: String {
        func box(_ t: String, _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> (box: CGRect, text: String) {
            (CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), t)
        }
        return PlayerScreenshot.lines(from: [
            box("6:10", 0.930, 0.928, 0.969, 0.950), box("85", 0.940, 0.899, 0.958, 0.915),
            box("Angel Down", 0.535, 0.852, 0.773, 0.916), box("Prize", 0.324, 0.700, 0.344, 0.713),
            box("Chapter XVI", 0.602, 0.679, 0.708, 0.709), box("\"This novel leaves", 0.105, 0.679, 0.147, 0.691),
            box("you breathless.\"", 0.106, 0.667, 0.145, 0.680), box("02:29", 0.032, 0.362, 0.064, 0.378),
            box("6h 5s left", 0.435, 0.361, 0.486, 0.378), box("- 11:34", 0.850, 0.362, 0.888, 0.380),
            box("30", 0.339, 0.246, 0.365, 0.273), box("30", 0.555, 0.252, 0.577, 0.275),
            box("1.0×", 0.097, 0.110, 0.134, 0.136),
        ])
    }

    func testReadsTheWideLayoutWithTheCoverBesideTheChapter() {
        let r = PlayerScreenshot.read(wideLayout, chapters: romanChapters)
        XCTAssertEqual(r, .init(chapterTitle: "Chapter XVI", chapterIndex: 2, chapterElapsed: 149, chapterLeft: 694,
                                bookLeft: 21605, speed: 1), wideLayout)
        XCTAssertEqual(PlayerScreenshot.audioPosition(r, chapters: romanChapters, totalSeconds: 30525), 8920)
        // The share extension asks this first, before it knows the book.
        XCTAssertTrue(AudibleLog.isPlayer(PlayerScreenshot.read(wideLayout)))
        // A chapter that is only a name is found beside the cover too.
        let named = "\"This novel leaves\tThe Gaff\n00:01\t6h 5s left\t- 00:02"
        XCTAssertEqual(PlayerScreenshot.read(named, chapters: romanChapters).chapterIndex, 1)
    }

    func testReadsEveryWayAudibleWritesTheTimeLeft() {
        for (text, seconds) in [("6h 4m left", 21840), ("6h 5s left", 21605), ("6h left", 21600), ("4m 5s left", 245), ("45s left", 45)] {
            XCTAssertEqual(PlayerScreenshot.read(text).bookLeft, seconds, text)
        }
        XCTAssertNil(PlayerScreenshot.read("nothing left").bookLeft)
    }

    func testNamesAChapterThatIsOnlyANumber() {
        for (title, name) in ["I": "Chapter I", "IV.": "Chapter IV", "xii": "Chapter XII", "12": "Chapter 12", "01": "Chapter 1",
                              "Six": "Chapter Six", "TWENTY-ONE": "Chapter Twenty-One", "\u{200B}Two": "Chapter Two"] {
            XCTAssertEqual(Chapters.name(title), name)
        }
        for title in ["Prologue", "Chapter 1", "1. The Storm", "1921", "Vi", "Liv", "MIX", "IIII", "10%", "Part I", "", "—"] {
            XCTAssertEqual(Chapters.name(title), title)
        }
        // Stoner, whose card on Home said only "I".
        XCTAssertEqual(Chapters.names(["Introduction", "Stoner", "I", "II"]), ["Introduction", "Stoner", "Chapter I", "Chapter II"])
        XCTAssertEqual(Chapters.names(["Prologue", "1921", "One", "Two"]), ["Prologue", "1921", "Chapter One", "Chapter Two"])
        XCTAssertEqual(Chapters.names(["I", "1", "2", "II", "3"]), ["I", "Chapter 1", "Chapter 2", "II", "Chapter 3"])
    }

    func testAPartOrASectionIsNotAChapter() {
        for titles in [
            ["I", "Chapter 1", "Chapter 2", "II"], // The 5th Wave
            ["Chapter 1", "One", "Two", "Three"], // Billy Summers
            ["Ten", "Emmett", "Nine", "Duchess"], // The Lincoln Highway
            ["I", "1. The Storm", "2. The Calm", "II"],
            ["A", "B", "C", "I"], ["", "—"], [],
        ] {
            XCTAssertEqual(Chapters.names(titles), titles)
        }
    }

    func testBareNumbersLineUpWithTheAudiobook() {
        let stoner = Chapters.merge(.init(
            text: ["Introduction", "I", "II"].enumerated().map { .init(title: $1, startPercent: Double($0) * 30) },
            audio: ["Opening Credits", "Chapter 1", "Chapter 2"].enumerated().map { .init(title: $1, startSeconds: $0 * 100) },
            audioSeconds: 300
        ))
        XCTAssertEqual(stoner.map(\.title), ["Introduction", "Chapter I", "Chapter II"])
        XCTAssertEqual(stoner.map(\.audioStart), [nil, 100, 200])
        XCTAssertEqual(AudioMarks.named([AudioMark(title: "1", start: 0), AudioMark(title: "2", start: 60)]).map(\.title), ["Chapter 1", "Chapter 2"])
    }

    func testAPauseButtonIsNotAChapter() {
        let bare = Chapters.merge(.init(text: ["I", "II", "30"].enumerated().map { .init(title: $1, startPercent: Double($0) * 30) }))
        XCTAssertNil(PlayerScreenshot.read("K\t30\tII\t30", chapters: bare).chapterIndex)
        // A line of its own is the chapter, as Audible shows one called only "II".
        XCTAssertEqual(PlayerScreenshot.read("II\n02:29\t6h 5s left\t- 11:34", chapters: bare).chapterTitle, "Chapter II")
    }

    func testDurations() {
        XCTAssertEqual(LogProgressSheet.duration("6:12"), 6 * 3600 + 12 * 60)
        XCTAssertEqual(LogProgressSheet.duration("6h 12m"), 6 * 3600 + 12 * 60)
        XCTAssertEqual(LogProgressSheet.duration("45m"), 45 * 60)
        XCTAssertEqual(LogProgressSheet.clock("14:03"), 843)
        XCTAssertEqual(LogProgressSheet.clock("-1:02:41"), 3761)
        XCTAssertNil(LogProgressSheet.duration("soon"))
    }

    func testChapterCountSkipsCreditsPartsAndPictures() {
        var yumi = ["Opening Credits", "Dedication", "Part 1", "Chapter 01", "Chapter 02", "Illustration Description", "Chapter 03"]
        yumi += (4 ... 23).map { String(format: "Chapter %02d", $0) }
        yumi += ["Part 2", "Illustration Description", "Chapter 24", "Illustration Description", "Chapter 24 continued"]
        yumi += (25 ... 41).map { "Chapter \($0)" }
        yumi += ["Chapter 41 continued", "Epilogue", "Another Epilogue", "Postscript", "Acknowledgments", "About the Author",
                 "About the Narrators and Producer", "Closing Credits"]
        XCTAssertEqual(Chapters.count(yumi), 41)
        XCTAssertEqual(Chapters.count(["Prologue", "The Boy Who Lived", "The Vanishing Glass", "Chapter 3", "Epilogue"]), 5)
        XCTAssertEqual(Chapters.count(["Opening Credits", "Part One", "Part Two", "Part Three", "End Credits"]), 3)
        XCTAssertEqual(Chapters.count(["Book One: The Gathering", "1", "2", "3", "Book Two: The Storm", "4", "5"]), 5)
        XCTAssertEqual(Chapters.count(["The Book of Shadows", "Book of Days", "Act of War"]), 3)
        XCTAssertEqual(Chapters.count(["Opening Credits"] + (1 ... 9).map { "Part \($0)" } + ["End Credits", "Preview"]), 9)
        XCTAssertNil(Chapters.count([]))
    }
}
