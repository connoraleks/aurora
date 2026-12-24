import XCTest
@testable import Aurora

/// Your library's rows carry where you put each book (AuroraAPI.library), as the website's
/// do (withOwnPlacement in src/lib/data.ts).
final class LibraryPlacementTests: XCTestCase {
    /// A row as the library query returns it.
    private func row(_ id: UUID, library: Int = 0, read: Int = 0, stack: UUID? = nil, stackPlace: Int = 0) -> [String: Any] {
        var row: [String: Any] = [
            "id": id.uuidString, "book_id": UUID().uuidString, "status": "finished", "progress_percent": 100,
            "review_has_spoilers": false, "moods": [String](), "spoiler_shield": true, "updated_at": "2026-12-01T00:00:00Z",
            "library_position": library, "read_position": read, "stack_position": stackPlace,
            "book": ["id": UUID().uuidString, "title": "Dune", "authors": ["Frank Herbert"]] as [String: Any],
        ]
        row["stack_id"] = stack.map { $0.uuidString as Any } ?? NSNull()
        return row
    }

    private func decode(_ rows: [[String: Any]]) throws -> [PlacedShelfEntry] {
        try JSONDecoder().decode([PlacedShelfEntry].self, from: JSONSerialization.data(withJSONObject: rows))
    }

    func testARowIsTheShelfEntryAndWhereYouPutIt() throws {
        let id = UUID(), stack = UUID()
        let rows = try decode([row(id, library: 3, read: 2, stack: stack, stackPlace: 1)])
        XCTAssertEqual(rows.first?.entry.id, id)
        XCTAssertEqual(rows.first?.entry.book.title, "Dune")
        XCTAssertEqual(rows.first?.libraryPosition, 3)
        XCTAssertEqual(rows.first?.readPosition, 2)
        XCTAssertEqual(rows.first?.stackId, stack)
        XCTAssertEqual(rows.first?.stackPosition, 1)
    }

    func testOnlyPlacedAndStackedBooksAppear() throws {
        let placed = UUID(), onReadShelf = UUID(), stacked = UUID(), stackedInOrder = UUID(), plain = UUID(), stack = UUID()
        let placement = ShelfPlacement(try decode([
            row(placed, library: 2),
            row(onReadShelf, read: 5),
            row(stacked, stack: stack),
            row(stackedInOrder, stack: stack, stackPlace: 1),
            // A place in a stack means nothing once the book has left the stack.
            row(plain, stackPlace: 4),
        ]))
        XCTAssertEqual(placement.libraryOrder, [placed: 2])
        XCTAssertEqual(placement.readOrder, [onReadShelf: 5])
        XCTAssertEqual(placement.stackOf, [stacked: stack, stackedInOrder: stack])
        XCTAssertEqual(placement.stackOrder, [stackedInOrder: 1])
    }

    /// A row without the placement columns (an older snapshot of the shelf) is a book you
    /// have not placed.
    func testARowWithoutPlacesIsNotPlaced() throws {
        let id = UUID()
        var bare = row(id)
        for key in ["library_position", "read_position", "stack_id", "stack_position"] { bare[key] = nil }
        XCTAssertEqual(ShelfPlacement(try decode([bare])), ShelfPlacement())
    }
}
