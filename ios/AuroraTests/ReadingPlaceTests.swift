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

    func testALatePlaceIsOfferedWhenTheBookWouldHaveOpenedThere() {
        func there(_ percent: Double, after seconds: TimeInterval) -> ReadingPlace {
            ReadingPlace(chapterIndex: 6, offset: 10, percent: percent, readAt: monday.addingTimeInterval(seconds))
        }
        var here = book(readAt: monday)
        XCTAssertTrue(PlaceRules.offersLate(there(55, after: 60), for: here))
        XCTAssertTrue(PlaceRules.offersLate(there(12, after: 60), for: here), "Read last wins, behind or ahead.")
        XCTAssertFalse(PlaceRules.offersLate(there(55, after: -60), for: here), "Read here since.")
        XCTAssertFalse(PlaceRules.offersLate(there(40.5, after: 60), for: here), "The page it opened on, or near it.")
        XCTAssertTrue(PlaceRules.offersLate(there(30, after: 60), for: book(readAt: nil)), "Never opened here.")

        // It opened at what the shelf said: a place near that isn't news, and one logged over isn't either.
        here.pendingShelfPercent = 70
        here.pendingShelfAt = monday.addingTimeInterval(3600)
        XCTAssertFalse(PlaceRules.offersLate(there(70.4, after: 60), for: here))
        XCTAssertFalse(PlaceRules.offersLate(there(55, after: 60), for: here))
        XCTAssertTrue(PlaceRules.offersLate(there(80, after: 7200), for: here))

        // It opened at the place fetched before, and that is the one the account has.
        var known = book(readAt: monday)
        known.otherPlace = there(55, after: 60)
        XCTAssertFalse(PlaceRules.offersLate(there(55, after: 60), for: known))
        XCTAssertTrue(PlaceRules.offersLate(there(60, after: 120), for: known))
    }

    func testALateComicPageIsOffered() {
        let here = comic(page: 11, readAt: monday)
        func there(_ page: Int) -> ReadingPlace { ReadingPlace(page: page, percent: Double(page) / 44 * 100, readAt: monday.addingTimeInterval(60)) }
        XCTAssertTrue(PlaceRules.offersLate(there(20), for: here))
        XCTAssertFalse(PlaceRules.offersLate(there(12), for: here), "The page beside it.")
    }

    @MainActor
    func testASlowAnswerNeverHoldsTheBook() async throws {
        let place = ReadingPlace(page: 20, percent: 45, readAt: monday)
        let quick = PlaceLookup { place }
        let isQuickIn = await quick.answersInTime(.seconds(20))
        XCTAssertTrue(isQuickIn)
        let answer = await quick.place()
        XCTAssertEqual(answer, place)

        // An answer that never comes, on a connection that hangs.
        let (gate, open) = AsyncStream<Void>.makeStream()
        let slow = PlaceLookup {
            for await _ in gate { break }
            return place
        }
        let asked = ContinuousClock.now
        let isSlowIn = await slow.answersInTime(.milliseconds(50))
        XCTAssertFalse(isSlowIn)
        XCTAssertLessThan(ContinuousClock.now - asked, .seconds(10))
        open.yield()
        let late = await slow.place()
        XCTAssertEqual(late, place, "It still comes, to be offered.")
        let isInNow = await slow.answersInTime(.zero)
        XCTAssertTrue(isInNow)
    }

    func testTheOfferSaysWhereAndGoesAwayWhenYouReadOn() {
        var offer = JumpBack<ReadingPlace>()
        offer.willJump(from: .init(position: ReadingPlace(page: 211, percent: 60, readAt: monday), label: "page 212"))
        XCTAssertEqual(offer.offerTitle, "Go to page 212")
        for _ in 0 ..< 3 { offer.didTurnPage() }
        XCTAssertNil(offer.offerTitle)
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

    func testAnOfferTakenIsLaterThanEverythingElse() {
        // In the same second as a page turned here, and with the other device's clock ahead.
        for seconds in [-3600.0, 0, 90] {
            var here = book(readAt: monday)
            let other = ReadingPlace(chapterIndex: 6, offset: 10, percent: 55, readAt: monday.addingTimeInterval(seconds))
            here.went(to: other, now: monday)
            XCTAssertEqual(here.percent, 55)
            XCTAssertEqual(here.placeChangedAt, monday.addingTimeInterval(max(seconds, 0) + 1))
            XCTAssertEqual(PlaceRules.unsent(in: [here]).count, 1)
        }
    }
}
