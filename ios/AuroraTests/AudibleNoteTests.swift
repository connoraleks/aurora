import XCTest
@testable import Aurora

/// The buttons on the "Log Audible Screenshot" Shortcuts action's notification.
final class AudibleNoteTests: XCTestCase {
    private func choice(_ n: Int, _ percent: Double) -> AudibleLog.Choice {
        .init(id: UUID(uuidString: "00000000-0000-4000-8000-00000000000\(n)")!,
              place: .init(percent: percent, positionSeconds: 5_000, totalSeconds: 36_000, chapter: "Chapter 2", byChapter: false, speed: 1.5))
    }

    /// What iOS hands back after a press is what was posted, and only that note's buttons answer.
    private func pressed(_ button: String, on note: AudibleNote) -> AudibleNote.Answer? {
        AudibleNote(stored: note.stored)?.answer(to: button)
    }

    func testASavedPlaceCanBeUndone() {
        let note = AudibleNote.saved(choice(1, 15))
        XCTAssertEqual(note.buttons.map(\.title), ["Undo"])
        XCTAssertEqual(pressed(note.buttons[0].id, on: note), .undo(choice(1, 15)))
    }

    func testAnEarlierPlaceOffersMovingBackOrKeeping() {
        let note = AudibleNote.earlier(choice(1, 15), at: 33.9)
        XCTAssertEqual(note.buttons.map(\.title), ["Move back", "Keep 33%"])
        XCTAssertEqual(pressed(note.buttons[0].id, on: note), .save(choice(1, 15)))
        XCTAssertEqual(pressed(note.buttons[1].id, on: note), .keep)
    }

    func testWhichBookListsTheLikeliestFour() {
        let choices = (1...5).map { choice($0, Double($0) * 10) }
        let note = AudibleNote.which(choices, titles: ["One", "Two", "Three", "Four", "Five"])
        XCTAssertEqual(note.buttons.map(\.title), ["One", "Two", "Three", "Four"], "iOS shows four buttons at most")
        XCTAssertEqual(pressed(note.buttons[2].id, on: note), .pick(choices[2]))
    }

    func testAnythingElseAnswersNothing() {
        XCTAssertNil(pressed("book-7", on: .which([choice(1, 10)], titles: ["One"])))
        XCTAssertNil(pressed("undo", on: .earlier(choice(1, 15), at: 33)))
        XCTAssertNil(AudibleNote(stored: "{}"))
    }

    // MARK: - Finding the log to take back

    func testUndoTakesBackTheLogItMadeAndNoOther() {
        let logs: [(id: Int, format: String, percent: Double, position: Int?)] = [
            (9, "audiobook", 40, 14_400), (8, "ebook", 15, nil), (7, "audiobook", 15, 5_000), (6, "audiobook", 15, 5_000),
        ]
        XCTAssertEqual(AudibleNote.logId(for: choice(1, 15).place, in: logs), 7, "newest first")
        XCTAssertNil(AudibleNote.logId(for: choice(1, 22).place, in: logs))
    }
}
