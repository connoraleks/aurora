import XCTest
@testable import Aurora

/// The note with Undo after a book moves (src/components/ui/note.tsx on the website).
@MainActor
final class ShelfUndoTests: XCTestCase {
    func testSaysWhereTheBookWentInTheWebsitesWords() {
        XCTAssertEqual(ShelfUndo.text(movedTo: "finished"), "Finished. Nice one!")
        XCTAssertEqual(ShelfUndo.text(movedTo: "reading"), "Moved to Reading now")
        XCTAssertEqual(ShelfUndo.text(movedTo: "want_to_read"), "Moved to Want to read")
        XCTAssertEqual(ShelfUndo.text(movedTo: "did_not_finish"), "Moved to Didn't finish")
    }

    func testStaysLongerWhenThereIsSomethingToTap() {
        XCTAssertGreaterThan(ShelfUndo.ticks(canUndo: true), ShelfUndo.ticks(canUndo: false))
    }

    func testGoesByItselfAndTheNewestNoteWins() async throws {
        let notes = ShelfUndo(tick: .milliseconds(1), isCovered: { false })
        notes.show("Moved to Reading now", undo: {})
        notes.show("Finished. Nice one!", undo: {})
        XCTAssertEqual(notes.note?.text, "Finished. Nice one!")
        for _ in 0 ..< 200 where notes.note != nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(notes.note)
    }

    func testWaitsWhileSomethingCoversIt() async throws {
        var covered = true
        let notes = ShelfUndo(tick: .milliseconds(1), isCovered: { covered })
        notes.show("Finished. Nice one!", undo: {})
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNotNil(notes.note, "An achievement's card is over it")
        covered = false
        for _ in 0 ..< 200 where notes.note != nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(notes.note)
    }

    func testANoteInTheLogIsTrimmedAndAnEmptyOneIsNone() {
        XCTAssertEqual(AuroraAPI.logNote("  That ending!\n"), "That ending!")
        XCTAssertNil(AuroraAPI.logNote(" \n "))
        XCTAssertEqual(AuroraAPI.logNote(String(repeating: "a", count: 1200))?.count, 1000)
    }
}
