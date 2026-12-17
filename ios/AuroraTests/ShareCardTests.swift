import XCTest
@testable import Aurora

/// Reading-moment pictures: what the app asks the website for and what the files are called.
/// File names match src/domain/share-card.test.ts.
final class ShareCardTests: XCTestCase {
    private let bookId = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!

    func testFileNamesFollowWhatThePictureShows() {
        XCTAssertEqual(ShareCard.Request(.finished(bookId: bookId, title: "Piranesi")).fileName, "piranesi-finished.png")
        XCTAssertEqual(ShareCard.Request(.streak(days: 12)).fileName, "reading-streak.png")
        XCTAssertEqual(ShareCard.Request(.clubPick(clubBookId: bookId, bookId: bookId, clubName: "The Night Owls!", title: "X")).fileName, "the-night-owls-pick.png")
        XCTAssertEqual(ShareCard.Request(.year(2026)).fileName, "2026-in-books.png")
        XCTAssertEqual(ShareCard.Request(.portrait).fileName, "reader-portrait.png")
        XCTAssertEqual(ShareCard.Request(.portrait).payload["kind"], "portrait")
        XCTAssertEqual(ShareCard.Request(.portrait).link, AppConfig.webURL)
        XCTAssertEqual(ShareCard.Request(.finished(bookId: bookId, title: "!!!")).fileName, "book-finished.png")
    }

    func testPayloadNamesTheKindAndLowercaseIds() {
        let finished = ShareCard.Request(.finished(bookId: bookId, title: "Piranesi")).payload
        XCTAssertEqual(finished["kind"], "finished")
        XCTAssertEqual(finished["bookId"], "6f9619ff-8b86-d011-b42d-00c04fc964ff")
        XCTAssertEqual(ShareCard.Request(.streak(days: 3)).payload["tz"], TimeZone.current.identifier)
        XCTAssertEqual(ShareCard.Request(.clubPick(clubBookId: bookId, bookId: bookId, clubName: "C", title: "T")).payload["kind"], "club_pick")
    }

    func testTheLinkGoesToTheBookOrTheWebsite() {
        XCTAssertEqual(ShareCard.Request(.finished(bookId: bookId, title: "P")).link.absoluteString, "https://bookworms.live/books/6f9619ff-8b86-d011-b42d-00c04fc964ff")
        XCTAssertEqual(ShareCard.Request(.year(2026)).link, AppConfig.webURL)
    }

    func testJanuaryOffersLastYearToo() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let january = calendar.date(from: DateComponents(year: 2027, month: 1, day: 5))!
        let june = calendar.date(from: DateComponents(year: 2027, month: 6, day: 5))!
        XCTAssertEqual(ShareCard.shareableYears(today: january, booksThisYear: 0, calendar: calendar), [2026])
        XCTAssertEqual(ShareCard.shareableYears(today: january, booksThisYear: 1, calendar: calendar), [2026, 2027])
        XCTAssertEqual(ShareCard.shareableYears(today: june, booksThisYear: 0, calendar: calendar), [])
        XCTAssertEqual(ShareCard.shareableYears(today: june, booksThisYear: 4, calendar: calendar), [2027])
    }
}
