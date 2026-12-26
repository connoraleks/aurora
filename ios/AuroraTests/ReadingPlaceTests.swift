import XCTest
@testable import Aurora

/// Where a book opens when it is read on more than one device (`PlaceRules`).
final class ReadingPlaceTests: XCTestCase {
    private let monday = Date(timeIntervalSince1970: 1_800_000_000)

    private func book(percent: Double = 40, index: Int = 4, offset: Int = 1200, readAt: Date?) -> LocalBook {
        var book = LocalBook(id: UUID(), fileName: "a.epub", title: "Piranesi", authors: ["Susanna Clarke"], addedAt: monday, bookKey: "piranesi")
        if readAt != nil {
            book.lastLocatorJSON = #"{"href":"c5.xhtml","index":\#(index),"offset":\#(offset),"v":2}"#
            book.percent = percent
        }
        book.placeChangedAt = readAt
        return book
    }

    private func comic(page: Int, readAt: Date?) -> LocalBook {
        var book = LocalBook(id: UUID(), fileName: "a.cbz", title: "Saga 1", authors: [], addedAt: monday, bookKey: "comic:1-44")
        book.comic = LocalComic(pageCount: 44, page: page, format: "zip")
        book.placeChangedAt = readAt
        return book
    }

    func testAPlaceIsThePageItself() throws {
        let place = try XCTUnwrap(ReadingPlace(of: book(readAt: monday)))
        XCTAssertEqual(place, ReadingPlace(chapterIndex: 4, offset: 1200, href: "c5.xhtml", percent: 40, readAt: monday))
        XCTAssertEqual(ReadingPlace(of: comic(page: 12, readAt: monday))?.page, 12)
        XCTAssertNil(ReadingPlace(of: book(readAt: nil)), "Never opened: there is no place to send.")
    }

    func testAPlaceComesBackFromTheAccountAsItWent() throws {
        let place = try XCTUnwrap(ReadingPlace(of: book(readAt: monday)))
        let sent = try JSONEncoder().encode(PlaceRow(place, bookKey: "piranesi"))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: sent) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["book_key", "chapter_index", "char_offset", "href", "page", "percent", "updated_at"])
        XCTAssertEqual(try JSONDecoder().decode(PlaceRow.self, from: sent).place, place)
    }

    func testThePageReadLastWinsAheadOrBehind() {
        var here = book(readAt: monday)
        let behind = ReadingPlace(chapterIndex: 1, offset: 10, percent: 8, readAt: monday.addingTimeInterval(60))
        here.otherPlace = behind
        XCTAssertEqual(PlaceRules.opening(of: here), .other(behind))
        XCTAssertTrue(PlaceRules.offersWayBack(from: here, to: behind))

        here.otherPlace = ReadingPlace(chapterIndex: 9, offset: 10, percent: 90, readAt: monday.addingTimeInterval(-60))
        XCTAssertEqual(PlaceRules.opening(of: here), .saved)
    }

    func testProgressLoggedAnotherWaySinceWins() {
        var here = book(readAt: monday)
        let other = ReadingPlace(chapterIndex: 6, offset: 10, percent: 55, readAt: monday.addingTimeInterval(60))
        here.otherPlace = other
        here.pendingShelfPercent = 70
        here.pendingShelfAt = monday.addingTimeInterval(3600)
        XCTAssertEqual(PlaceRules.opening(of: here), .shelf(70))
        // The other device's own save of that page: the exact page is better.
        here.pendingShelfPercent = 55.4
        XCTAssertEqual(PlaceRules.opening(of: here), .other(other))
        // Logged before that page was read.
        here.pendingShelfPercent = 70
        here.pendingShelfAt = monday
        XCTAssertEqual(PlaceRules.opening(of: here), .other(other))
    }

    func testOpeningThereLeavesNothingToSend() {
        var here = book(readAt: monday)
        let other = ReadingPlace(chapterIndex: 6, offset: 10, percent: 55, readAt: monday.addingTimeInterval(60))
        here.otherPlace = other
        here.pendingShelfPercent = 55
        here.opened(at: .other(other))
        XCTAssertNil(here.otherPlace)
        XCTAssertNil(here.pendingShelfPercent)
        XCTAssertTrue(PlaceRules.unsent(in: [here]).isEmpty)
        here.placeMoved(now: monday.addingTimeInterval(120))
        XCTAssertEqual(PlaceRules.unsent(in: [here]).map(\.row.bookKey), ["piranesi"])
    }

    func testArrivalsGoToTheRightFile() {
        let epub = book(readAt: monday), saga = comic(page: 3, readAt: nil)
        let later = monday.addingTimeInterval(60)
        let rows = [
            PlaceRow(ReadingPlace(chapterIndex: 1, offset: 5, percent: 12, readAt: later), bookKey: "piranesi"),
            PlaceRow(ReadingPlace(page: 20, percent: 45, readAt: later), bookKey: "comic:1-44"),
            PlaceRow(ReadingPlace(chapterIndex: 1, offset: 5, percent: 12, readAt: later), bookKey: "another"),
        ]
        let found = PlaceRules.arrivals(rows, in: [epub, saga])
        XCTAssertEqual(found[epub.id]?.percent, 12)
        XCTAssertEqual(found[saga.id]?.page, 20)
        XCTAssertEqual(found.count, 2)
    }

    func testTwoFilesWithOneKeySendTheLastPlaceOnce() {
        let older = book(percent: 10, readAt: monday), newer = book(percent: 30, readAt: monday.addingTimeInterval(60))
        let waiting = PlaceRules.unsent(in: [newer, older])
        XCTAssertEqual(waiting.map(\.book), [newer.id])
    }
}
