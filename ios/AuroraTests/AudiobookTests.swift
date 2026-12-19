import XCTest
@testable import Aurora

final class AudioTimelineTests: XCTestCase {
    private let timeline = AudioTimeline(tracks: [
        AudioTrack(fileName: "0001.mp3", seconds: 100),
        AudioTrack(fileName: "0002.mp3", seconds: 200),
        AudioTrack(fileName: "0003.mp3", seconds: 50),
    ])

    func testFilesLineUpEndToEnd() {
        XCTAssertEqual(timeline.starts, [0, 100, 300])
        XCTAssertEqual(timeline.total, 350)
    }

    func testATimeFindsItsFile() {
        XCTAssertEqual(timeline.locate(0).track, 0)
        XCTAssertEqual(timeline.locate(99.5).track, 0)
        XCTAssertEqual(timeline.locate(99.5).offset, 99.5, accuracy: 0.001)
        // A file's last instant is the next file's first.
        XCTAssertEqual(timeline.locate(100).track, 1)
        XCTAssertEqual(timeline.locate(100).offset, 0, accuracy: 0.001)
        XCTAssertEqual(timeline.locate(349).track, 2)
        XCTAssertEqual(timeline.locate(349).offset, 49, accuracy: 0.001)
    }

    func testTheVeryEndIsTheEndOfTheLastFile() {
        XCTAssertEqual(timeline.locate(350).track, 2)
        XCTAssertEqual(timeline.locate(350).offset, 50, accuracy: 0.001)
        XCTAssertEqual(timeline.locate(9999).offset, 50, accuracy: 0.001)
        XCTAssertEqual(timeline.locate(-5).track, 0)
        XCTAssertEqual(timeline.locate(-5).offset, 0, accuracy: 0.001)
    }

    func testAFileAndOffsetGiveATime() {
        XCTAssertEqual(timeline.time(track: 1, offset: 30), 130)
        XCTAssertEqual(timeline.time(track: 2, offset: 500), 350)
        XCTAssertEqual(timeline.time(track: 7, offset: 10), 0)
    }

    func testNoFiles() {
        let empty = AudioTimeline(tracks: [])
        XCTAssertEqual(empty.total, 0)
        XCTAssertEqual(empty.locate(10).track, 0)
        XCTAssertEqual(empty.locate(10).offset, 0)
    }
}

final class AudioMarksTests: XCTestCase {
    private let marks = [
        AudioMark(title: "Opening", start: 12),
        AudioMark(title: "Chapter 1", start: 600),
        AudioMark(title: "Chapter 2", start: 1200),
    ]

    func testTheChapterPlayingIsTheLastOneStarted() {
        XCTAssertEqual(AudioMarks.index(at: 0, in: marks), 0)
        XCTAssertEqual(AudioMarks.index(at: 599, in: marks), 0)
        XCTAssertEqual(AudioMarks.index(at: 600, in: marks), 1)
        XCTAssertEqual(AudioMarks.index(at: 5000, in: marks), 2)
        XCTAssertNil(AudioMarks.index(at: 10, in: []))
    }

    func testASeekToAChapterStartLandsInThatChapter() {
        // The player lands a few milliseconds short of where it was asked to go.
        XCTAssertEqual(AudioMarks.index(at: 599.97, in: marks), 1)
    }

    func testChapterRanges() {
        // The first chapter runs from the very start, whatever its mark says.
        XCTAssertEqual(AudioMarks.range(of: 0, in: marks, total: 2000), 0 ... 600)
        XCTAssertEqual(AudioMarks.range(of: 1, in: marks, total: 2000), 600 ... 1200)
        XCTAssertEqual(AudioMarks.range(of: 2, in: marks, total: 2000), 1200 ... 2000)
        XCTAssertEqual(AudioMarks.range(of: 9, in: marks, total: 2000), 0 ... 2000)
    }
}

final class AudioPlaceTests: XCTestCase {
    // The same ten-hour audiobook and text list as ChaptersTests.
    private let text: [Chapters.TextChapter] = [
        .init(title: "Prologue", startPercent: 0),
        .init(title: "Chapter 1", startPercent: 5),
        .init(title: "Chapter 2", startPercent: 40),
        .init(title: "Chapter 3", startPercent: 80),
    ]
    private let fileMarks = [
        AudioMark(title: "Opening Credits", start: 0),
        AudioMark(title: "Prologue", start: 120),
        AudioMark(title: "Chapter 1", start: 2000),
        AudioMark(title: "Chapter 2", start: 14000),
        AudioMark(title: "Chapter 3", start: 30000),
        AudioMark(title: "End Credits", start: 35900),
    ]

    private func audio(marks: [AudioMark], seconds: Double = 36000) -> LocalAudio {
        LocalAudio(tracks: [AudioTrack(fileName: "0001.m4b", seconds: seconds)], chapters: marks)
    }

    func testWithoutChaptersItIsPlainTime() {
        let place = AudioPlace(total: 36000)
        XCTAssertFalse(place.followsChapters)
        XCTAssertEqual(place.percent(at: 18000), 50)
        XCTAssertEqual(place.percent(at: 36000), 100)
        XCTAssertEqual(place.percent(at: -5), 0)
        XCTAssertEqual(place.seconds(atPercent: 25), 9000, accuracy: 0.001)
        XCTAssertEqual(place.seconds(atPercent: 0), 0)
        XCTAssertEqual(place.seconds(atPercent: 100), 36000, accuracy: 0.001)
    }

    func testMatchingChaptersPinTheAudioToTheText() {
        let place = AudioPlace.make(audio: audio(marks: fileMarks), lists: .init(text: text))
        XCTAssertTrue(place.followsChapters)
        // The opening credits are before the book's first word.
        XCTAssertEqual(place.percent(at: 60), 0)
        // Chapter 1 runs 5% to 40% of the text and 2000 s to 14000 s of the audio.
        XCTAssertEqual(place.percent(at: 2000), 5)
        XCTAssertEqual(place.percent(at: 8000), 22.5)
        XCTAssertEqual(place.percent(at: 14000), 40)
        XCTAssertEqual(place.percent(at: 33000), 90)
        XCTAssertEqual(place.percent(at: 36000), 100)
    }

    func testAPercentOfTheTextFindsItsTimeInTheAudio() {
        let place = AudioPlace.make(audio: audio(marks: fileMarks), lists: .init(text: text))
        XCTAssertEqual(place.seconds(atPercent: 22.5), 8000, accuracy: 0.001)
        XCTAssertEqual(place.seconds(atPercent: 40), 14000, accuracy: 0.001)
        XCTAssertEqual(place.seconds(atPercent: 90), 33000, accuracy: 0.001)
        XCTAssertEqual(place.seconds(atPercent: 100), 36000, accuracy: 0.001)
        XCTAssertEqual(place.seconds(atPercent: 0), 0)
    }

    func testThereAndBackLandsInTheSamePlace() {
        let place = AudioPlace.make(audio: audio(marks: fileMarks), lists: .init(text: text))
        for seconds in stride(from: 500.0, to: 36000.0, by: 1700) {
            XCTAssertEqual(place.seconds(atPercent: place.percent(at: seconds)), seconds, accuracy: 4, "\(seconds)")
        }
    }

    func testNamesThatMatchByAccidentAreNotTrusted() {
        // "Chapter 1" of the audio starts more than half way through: not the text's chapter 1.
        let marks = [AudioMark(title: "Intro", start: 0), AudioMark(title: "Chapter 1", start: 20000), AudioMark(title: "Chapter 2", start: 30000)]
        let place = AudioPlace.make(audio: audio(marks: marks), lists: .init(text: text))
        XCTAssertFalse(place.followsChapters)
        XCTAssertEqual(place.percent(at: 18000), 50)
    }

    func testAFileWithoutChaptersUsesTheBooksAudioListForTheSameNarration() {
        let bookAudio = fileMarks.map { Chapters.AudioChapter(title: $0.title, startSeconds: Int($0.start)) }
        let lists = Chapters.Lists(text: text, audio: bookAudio, audioSeconds: 36000)
        XCTAssertTrue(AudioPlace.make(audio: audio(marks: [], seconds: 36100), lists: lists).followsChapters)
        // A different narration (an hour shorter): its times mean nothing here.
        XCTAssertFalse(AudioPlace.make(audio: audio(marks: [], seconds: 32400), lists: lists).followsChapters)
    }

    func testNoTextListMeansPlainTime() {
        XCTAssertFalse(AudioPlace.make(audio: audio(marks: fileMarks), lists: nil).followsChapters)
        XCTAssertFalse(AudioPlace.make(audio: audio(marks: fileMarks), lists: .init()).followsChapters)
    }

    func testItIsSavedWithTheFile() throws {
        var saved = audio(marks: fileMarks)
        saved.position = 8000
        saved.map = AudioPlace.make(audio: saved, lists: .init(text: text))
        let back = try JSONDecoder().decode(LocalAudio.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(back, saved)
        XCTAssertEqual(back.map?.percent(at: 8000), 22.5)
    }
}

final class ListeningGuardTests: XCTestCase {
    func testSmallJumpsCountAsListening() {
        var guardrail = ListeningGuard()
        XCTAssertTrue(guardrail.jumped(to: 41, place: 40))
        XCTAssertFalse(guardrail.isSkipping)
        XCTAssertTrue(guardrail.heard(0.5, at: 41, place: 41))
    }

    func testAFarJumpIsSkippingUntilHalfAMinuteIsHeard() {
        var guardrail = ListeningGuard()
        XCTAssertFalse(guardrail.jumped(to: 80, place: 40))
        XCTAssertTrue(guardrail.isSkipping)
        XCTAssertFalse(guardrail.heard(10, at: 80, place: 40))
        XCTAssertFalse(guardrail.heard(10, at: 80.1, place: 40))
        XCTAssertTrue(guardrail.heard(10, at: 80.2, place: 40))
        XCTAssertFalse(guardrail.isSkipping)
    }

    func testComingBackToTheirPlaceEndsSkipping() {
        var guardrail = ListeningGuard()
        XCTAssertFalse(guardrail.jumped(to: 80, place: 40))
        XCTAssertTrue(guardrail.jumped(to: 40.5, place: 40))
        XCTAssertFalse(guardrail.isSkipping)

        XCTAssertFalse(guardrail.jumped(to: 80, place: 40))
        XCTAssertTrue(guardrail.heard(1, at: 41, place: 40))
        XCTAssertFalse(guardrail.isSkipping)
    }
}

final class AudiobookControlsTests: XCTestCase {
    func testSleepTimerFadesOutOverItsLastSeconds() {
        XCTAssertEqual(SleepTimer.volume(remaining: 600), 1)
        XCTAssertEqual(SleepTimer.volume(remaining: 10), 1)
        XCTAssertEqual(SleepTimer.volume(remaining: 5), 0.5)
        XCTAssertEqual(SleepTimer.volume(remaining: 0), 0)
        XCTAssertEqual(SleepTimer.volume(remaining: -3), 0)
    }

    func testSleepTimerLabels() {
        XCTAssertEqual(SleepTimer.off.label, "Off")
        XCTAssertEqual(SleepTimer.minutes(15).label, "15 minutes")
        XCTAssertEqual(SleepTimer.minutes(60).label, "1 hour")
        XCTAssertEqual(SleepTimer.endOfChapter.label, "End of chapter")
    }

    func testPickingUpAfterAPauseStartsALittleEarlier() {
        XCTAssertEqual(SmartRewind.seconds(pausedFor: 30), 0)
        XCTAssertEqual(SmartRewind.seconds(pausedFor: 120), 5)
        XCTAssertEqual(SmartRewind.seconds(pausedFor: 1800), 15)
        XCTAssertEqual(SmartRewind.seconds(pausedFor: 7200), 30)
    }

    func testSpeedLabels() {
        XCTAssertEqual(PlaybackSpeed.label(1), "1\u{00D7}")
        XCTAssertEqual(PlaybackSpeed.label(1.1), "1.1\u{00D7}")
        XCTAssertEqual(PlaybackSpeed.label(1.25), "1.25\u{00D7}")
        XCTAssertEqual(PlaybackSpeed.label(0.75), "0.75\u{00D7}")
        XCTAssertEqual(PlaybackSpeed.label(2), "2\u{00D7}")
    }

    func testSpeedStaysInRange() {
        XCTAssertEqual(PlaybackSpeed.clamp(5), 3)
        XCTAssertEqual(PlaybackSpeed.clamp(0.1), 0.5)
        XCTAssertEqual(PlaybackSpeed.clamp(.nan), 1)
        XCTAssertEqual(PlaybackSpeed.clamp(1.249), 1.25)
        XCTAssertTrue(PlaybackSpeed.choices.allSatisfy { PlaybackSpeed.range.contains($0) })
    }
}

final class AudioFilesTests: XCTestCase {
    func testWhichFilesAreAudiobooks() {
        XCTAssertTrue(AudioFiles.isAudio(URL(fileURLWithPath: "/x/Dune.M4B")))
        XCTAssertTrue(AudioFiles.isAudio(URL(fileURLWithPath: "/x/01.mp3")))
        XCTAssertFalse(AudioFiles.isAudio(URL(fileURLWithPath: "/x/Dune.epub")))
        XCTAssertFalse(AudioFiles.isAudio(URL(fileURLWithPath: "/x/Dune")))
    }

    func testPartsPlayInTheOrderAPersonNumbersThem() {
        let urls = ["Part 10.mp3", "Part 2.mp3", "Part 1.mp3"].map { URL(fileURLWithPath: "/x/\($0)") }
        XCTAssertEqual(AudioFiles.sorted(urls).map(\.lastPathComponent), ["Part 1.mp3", "Part 2.mp3", "Part 10.mp3"])
    }

    func testChapterNamesDropTheBooksNameAndTheTrackNumber() {
        XCTAssertEqual(
            AudioFiles.chapterTitles(fileNames: ["Dune - 01 - The Beginning.mp3", "Dune - 02 - The Storm.mp3"]),
            ["The Beginning", "The Storm"]
        )
        XCTAssertEqual(AudioFiles.chapterTitles(fileNames: ["03_The_Storm.mp3", "04_Arrakis.mp3"]), ["The Storm", "Arrakis"])
    }

    func testWordsTheNamesShareStay() {
        XCTAssertEqual(AudioFiles.chapterTitles(fileNames: ["Chapter 1.mp3", "Chapter 2.mp3"]), ["Chapter 1", "Chapter 2"])
        XCTAssertEqual(AudioFiles.chapterTitles(fileNames: ["Part One.mp3", "Part Two.mp3"]), ["Part One", "Part Two"])
    }

    func testANumberAloneIsATrackNotAChapter() {
        // "Track 12" must never match the text's "Chapter 12".
        XCTAssertEqual(AudioFiles.chapterTitles(fileNames: ["01.mp3", "02.mp3"]), ["Track 1", "Track 2"])
        XCTAssertNotEqual(Chapters.key("Track 12"), Chapters.key("Chapter 12"))
    }

    func testBookNamesFromFileAndFolderNames() {
        XCTAssertEqual(AudioFiles.bookTitle(from: "Dune (Unabridged) [2021].m4b"), "Dune")
        XCTAssertEqual(AudioFiles.bookTitle(from: "The_Hobbit"), "The Hobbit")
        XCTAssertEqual(AudioFiles.bookTitle(from: "Mistborn Vol. 2"), "Mistborn Vol. 2")
    }

    @MainActor
    func testWhatWasPickedBecomesBooks() {
        func url(_ name: String) -> URL { URL(fileURLWithPath: "/x/\(name)") }
        // Each M4B is a whole audiobook.
        XCTAssertEqual(BookImporter.books(in: [url("a.m4b"), url("b.m4b")]), [[url("a.m4b")], [url("b.m4b")]])
        // MP3s picked together are the parts of one.
        XCTAssertEqual(BookImporter.books(in: [url("1.mp3"), url("2.mp3")]), [[url("1.mp3"), url("2.mp3")]])
        XCTAssertEqual(BookImporter.books(in: [url("x.epub"), url("1.mp3"), url("2.mp3")]), [[url("x.epub")], [url("1.mp3"), url("2.mp3")]])
        XCTAssertEqual(BookImporter.books(in: [url("x.epub")]), [[url("x.epub")]])
    }
}

final class FormatHandOverTests: XCTestCase {
    private let entry = UUID()

    private func file(_ name: String, percent: Double, audio: Bool, entry: UUID?) -> LocalBook {
        var book = LocalBook(id: UUID(), fileName: name, title: "Dune", authors: [], addedAt: Date(timeIntervalSince1970: 0))
        book.percent = percent
        book.shelfEntryId = entry
        if audio { book.audio = LocalAudio(tracks: [AudioTrack(fileName: "0001.m4b", seconds: 36000)], chapters: []) }
        return book
    }

    func testTheOtherFormatFollowsWhenItIsBehind() {
        let epub = file("dune.epub", percent: 42, audio: false, entry: entry)
        let audiobook = file("dune.audio", percent: 30, audio: true, entry: entry)
        XCTAssertEqual(LibraryStore.followers(of: epub, in: [epub, audiobook]), [audiobook.id])
        // The one that's behind doesn't pull the other back.
        XCTAssertEqual(LibraryStore.followers(of: audiobook, in: [epub, audiobook]), [])
    }

    func testFilesInTheSamePlaceStayPut() {
        let epub = file("dune.epub", percent: 42.1, audio: false, entry: entry)
        let audiobook = file("dune.audio", percent: 42, audio: true, entry: entry)
        XCTAssertEqual(LibraryStore.followers(of: epub, in: [epub, audiobook]), [])
    }

    func testOnlyTheSameBooksOtherFormatFollows() {
        let epub = file("dune.epub", percent: 42, audio: false, entry: entry)
        let otherBook = file("emma.audio", percent: 10, audio: true, entry: UUID())
        let unlinked = file("loose.audio", percent: 10, audio: true, entry: nil)
        let secondEpub = file("dune2.epub", percent: 10, audio: false, entry: entry)
        XCTAssertEqual(LibraryStore.followers(of: epub, in: [epub, otherBook, unlinked, secondEpub]), [])
        XCTAssertEqual(LibraryStore.followers(of: unlinked, in: [epub, otherBook, unlinked]), [])
    }

    func testOldLibrariesStillOpen() throws {
        // A book saved before audiobooks existed has no "audio" key.
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","fileName":"a.epub","title":"Dune","authors":[],"addedAt":"2026-12-01T00:00:00Z","percent":12}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let book = try decoder.decode(LocalBook.self, from: Data(json.utf8))
        XCTAssertFalse(book.isAudio)
        XCTAssertEqual(book.percent, 12)
    }
}
