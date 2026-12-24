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

    func testALibraryCardNamesYouOnlyWhileTheSwitchIsOn() {
        let named = ShareCard.Request(.libraryCard(username: "sam_reader", named: true))
        let nameless = ShareCard.Request(.libraryCard(username: "sam_reader", named: false))
        XCTAssertEqual(named.payload["kind"], "library_card")
        XCTAssertEqual(named.payload["tz"], TimeZone.current.identifier)
        XCTAssertEqual(named.fileName, "library-card.png")
        XCTAssertEqual(named.link.absoluteString, "https://bookworms.live/people/sam_reader")
        XCTAssertTrue(named.footnote.contains("your name"))
        // Without the name: no handle in what's asked for or sent along, and the note says so.
        XCTAssertEqual(nameless.link, AppConfig.webURL)
        XCTAssertFalse(nameless.payload.values.contains { $0.contains("sam_reader") })
        XCTAssertTrue(nameless.footnote.contains("doesn't name you"))
        XCTAssertNotEqual(named.accessibilityLabel, nameless.accessibilityLabel)
    }

    /// The plain link under the library card always points at your page, whatever the name switch says.
    func testYourPagesLinkIsSharedFromTheLibraryCard() {
        XCTAssertEqual(ShareCard.profileLink(username: "sam_reader").absoluteString, "https://bookworms.live/people/sam_reader")
        XCTAssertEqual(ShareCard.profileLinkLabel, "Share my profile")
    }

    func testALinkToSomeonesPageOpensIt() {
        XCTAssertEqual(DeepLinks.route(for: URL(string: "https://bookworms.live/people/sam_reader")!), .notification("/people/sam_reader"))
        XCTAssertEqual(AppNotification.destination(forPath: "/people/sam_reader"), .person("sam_reader"))
        // Not a username the website would make: left to the browser.
        XCTAssertNil(DeepLinks.route(for: URL(string: "https://bookworms.live/people/Sam%20Reader")!))
        XCTAssertNil(DeepLinks.route(for: URL(string: "https://bookworms.live/people/ab")!))
        XCTAssertNil(DeepLinks.route(for: URL(string: "https://bookworms.live/people/sam_reader/shelf")!))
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

    /// Without this key iOS leaves "Save Image" out of the share sheet and can't add to Photos.
    func testTheAppMaySavePicturesToPhotos() throws {
        let reason = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") as? String)
        XCTAssertFalse(reason.isEmpty)
    }

    func testSaveToPhotosButtonSaysWhatHappened() {
        XCTAssertEqual(PhotoSave.idle.label, "Save to Photos")
        XCTAssertEqual(PhotoSave.saving.label, "Saving…")
        XCTAssertEqual(PhotoSave.saved.label, "Saved to Photos")
        XCTAssertEqual(PhotoSave.saved.symbol, "checkmark")
        XCTAssertEqual(PhotoSave.failed("No").label, "Save to Photos")
    }
}
