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
        XCTAssertEqual(ShareCard.Request(.finished(bookId: bookId, title: "P")).link?.absoluteString, "https://bookworms.live/books/6f9619ff-8b86-d011-b42d-00c04fc964ff")
        XCTAssertEqual(ShareCard.Request(.year(2026)).link, AppConfig.webURL)
    }

    func testALibraryCardNamesYouOnlyWhileTheSwitchIsOn() {
        let named = ShareCard.Request(.libraryCard(username: "sam_reader", named: true))
        let nameless = ShareCard.Request(.libraryCard(username: "sam_reader", named: false))
        XCTAssertEqual(named.payload["kind"], "library_card")
        XCTAssertEqual(named.payload["tz"], TimeZone.current.identifier)
        XCTAssertEqual(named.fileName, "library-card.png")
        XCTAssertEqual(named.link?.absoluteString, "https://bookworms.live/people/sam_reader")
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
        XCTAssertEqual(ShareCard.profilePlainLink(username: "sam_reader").url, ShareCard.profileLink(username: "sam_reader"))
        XCTAssertEqual(ShareCard.profilePlainLink(username: "sam_reader").label, "Share my profile")
        XCTAssertNil(ShareCard.Request(.libraryCard(username: "sam_reader", named: true)).plainLink)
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

    func testTheBookmarkTheStackAndTheTopShelf() {
        let asked = ReadingPicture.allCases.map { ShareCard.Request(.reading($0)) }
        XCTAssertEqual(asked.map(\.payload["kind"]), ["bookmark", "stack", "top_shelf"])
        XCTAssertEqual(asked.map(\.fileName), ["bookmark.png", "book-stack.png", "top-shelf.png"])
        XCTAssertEqual(asked.map(\.isCutOut), [true, false, false])
        XCTAssertEqual(asked.first?.payload["tz"], TimeZone.current.identifier)
        XCTAssertTrue(asked.allSatisfy { $0.link == AppConfig.webURL })
        XCTAssertFalse(ShareCard.Request(.portrait).isCutOut)
    }

    func testTheBackOfTheLibraryCard() {
        let named = ShareCard.Request(.checkoutCard(username: "sam_reader", named: true))
        let nameless = ShareCard.Request(.checkoutCard(username: "sam_reader", named: false))
        XCTAssertEqual(named.payload["kind"], "checkout_card")
        XCTAssertEqual(named.payload["tz"], TimeZone.current.identifier)
        XCTAssertEqual(named.fileName, "checkout-card.png")
        XCTAssertEqual(named.link?.absoluteString, "https://bookworms.live/people/sam_reader")
        XCTAssertEqual(nameless.link, AppConfig.webURL)
        XCTAssertFalse(nameless.payload.values.contains { $0.contains("sam_reader") })
        XCTAssertTrue(nameless.footnote.contains("doesn't name you"))
    }

    func testAReadingMatch() {
        let nameless = ShareCard.Request(.readingMatch(friendId: bookId, named: false))
        XCTAssertEqual(nameless.payload, ["kind": "reading_match", "friendId": "6f9619ff-8b86-d011-b42d-00c04fc964ff"])
        XCTAssertEqual(nameless.fileName, "reading-match.png")
        XCTAssertEqual(nameless.link, AppConfig.webURL)
        XCTAssertTrue(nameless.footnote.contains("unless you show your names"))
        XCTAssertTrue(ShareCard.Request(.readingMatch(friendId: bookId, named: true)).footnote.contains("both your first names"))
    }

    func testAClubFinish() {
        let asked = ShareCard.Request(.clubFinish(clubBookId: bookId, bookId: bookId, clubName: "The Night Owls!"))
        XCTAssertEqual(asked.payload, ["kind": "club_finish", "clubBookId": "6f9619ff-8b86-d011-b42d-00c04fc964ff"])
        XCTAssertEqual(asked.fileName, "the-night-owls-ratings.png")
        XCTAssertEqual(asked.link?.absoluteString, "https://bookworms.live/books/6f9619ff-8b86-d011-b42d-00c04fc964ff")
        XCTAssertTrue(asked.footnote.contains("never whose it is"))
    }

    func testAYearInColor() {
        let asked = ShareCard.Request(.yearColor(2026))
        XCTAssertEqual(asked.payload["kind"], "year_color")
        XCTAssertEqual(asked.payload["tz"], TimeZone.current.identifier)
        XCTAssertEqual(asked.fileName, "2026-in-color.png")
        XCTAssertEqual(asked.link, AppConfig.webURL)
        XCTAssertFalse(asked.isCutOut)
        XCTAssertEqual(YearColor.title(2026), "My 2026 in color")
    }

    /// Same cases as "is offered once a year has enough in it" in year-color.test.ts.
    func testAYearInColorIsOfferedOnceItHasEnoughInIt() {
        XCTAssertEqual(YearColor.years(today: "2026-12-24", year: (16, 2), allTime: (16, 2)), [])
        XCTAssertEqual(YearColor.years(today: "2026-12-24", year: (30, 0), allTime: (30, 0)), [2026])
        XCTAssertEqual(YearColor.years(today: "2026-12-24", year: (0, 5), allTime: (0, 5)), [2026])
        XCTAssertEqual(YearColor.years(today: "2027-01-03", year: (3, 0), allTime: (80, 0)), [2026])
        XCTAssertEqual(YearColor.years(today: "2027-02-03", year: (31, 0), allTime: (80, 0)), [2027])
    }

    /// Same cases as "offers each once there's something on it" in reading-pictures.test.ts.
    func testEachPictureIsOfferedOnceThereIsSomethingOnIt() {
        func day(pages: Int = 0, seconds: Int = 0, percent: Double = 0, minutes: Int? = nil) -> ReadingStats.DayActivity {
            ReadingStats.DayActivity(date: "2026-12-24", pages: pages, seconds: seconds, percent: percent, minutes: minutes)
        }
        XCTAssertEqual(ReadingPicture.offered(today: nil, finished: 0), [])
        XCTAssertEqual(ReadingPicture.offered(today: day(pages: 3), finished: 1), [.bookmark, .stack])
        XCTAssertEqual(ReadingPicture.offered(today: day(), finished: 3), [.stack, .topShelf])
        for read in [day(seconds: 60), day(percent: 1), day(minutes: 25)] {
            XCTAssertEqual(ReadingPicture.offered(today: read, finished: 0), [.bookmark])
        }
        XCTAssertEqual(ReadingPicture.offered(today: day(seconds: 30, percent: 0.4), finished: 0), [])
    }

    func testAPublicPageReadsWhatTheDatabaseSends() throws {
        let sent = """
        {"username": "sam", "name": "Sam", "theme": {}, "portrait": null, "dates_hidden": true,
         "top_books": [{"id": "6f9619ff-8b86-d011-b42d-00c04fc964ff", "title": "Dune", "authors": ["Frank Herbert"], "cover_url": null}],
         "reading": [{"id": "6f9619ff-8b86-d011-b42d-00c04fc964ff", "title": "Dune", "authors": [], "cover_url": null, "percent": 31}],
         "finished": [{"id": "6f9619ff-8b86-d011-b42d-00c04fc964ff", "title": "Dune", "authors": [], "cover_url": null, "rating": 9},
                      {"id": "7f9619ff-8b86-d011-b42d-00c04fc964ff", "title": "Emma", "authors": [], "cover_url": null, "rating": null}]}
        """
        let page = try JSONDecoder().decode(PublicPage.self, from: Data(sent.utf8))
        XCTAssertEqual(page.topBooks.map(\.title), ["Dune"])
        XCTAssertEqual(page.reading.map(\.percent), [31])
        XCTAssertEqual(page.finished.map(\.rating), [9, nil])
        XCTAssertEqual(page.finishedHeading, "Books they rated highest")
        // A closed page is a plain null.
        XCTAssertNil(try JSONDecoder().decode(PublicPage?.self, from: Data("null".utf8)))
    }

    func testThePublicPageSwitchSaysWhyAnOnlyMePageStaysClosed() {
        XCTAssertEqual(PublicPage.hint(shelfVisibility: "friends"), PublicPage.openHint)
        XCTAssertEqual(PublicPage.hint(shelfVisibility: "only_me"), PublicPage.onlyMeHint)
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
