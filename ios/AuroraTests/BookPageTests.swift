import XCTest
@testable import Aurora

/// The book page's words and small rules. Same cases as src/domain/book-page.test.ts.
final class BookPageTests: XCTestCase {
    func testCompactCount() {
        XCTAssertEqual(BookPageCopy.compactCount(950), "950")
        XCTAssertEqual(BookPageCopy.compactCount(1000), "1k")
        XCTAssertEqual(BookPageCopy.compactCount(12_431), "12.4k")
        XCTAssertEqual(BookPageCopy.compactCount(250_300), "250k")
        XCTAssertEqual(BookPageCopy.compactCount(1_250_000), "1.3M")
    }

    func testHeadlinePrefersTheOutsideSourceWithTheMostRatings() {
        let ratings = BookRatings(
            bookWorms: BookRatings.BookWorms(ratingsCount: 6, average: 4.5, readers: 9, moods: [], pace: nil),
            openLibrary: BookRatings.OpenLibrary(average: 3.9, count: 12_431, wantToRead: 40, url: "https://openlibrary.org/works/OL1W"),
            google: BookRatings.Google(average: 3.8, count: 2104, url: nil)
        )
        XCTAssertEqual(BookPageCopy.headlineRating(ratings), BookPageCopy.Headline(average: 3.9, count: 12_431, source: "Open Library"))
    }

    func testHeadlineFallsBackToBookWormsThenNothing() {
        let own = BookRatings(
            bookWorms: BookRatings.BookWorms(ratingsCount: 6, average: 4.5, readers: 9, moods: [], pace: nil),
            openLibrary: BookRatings.OpenLibrary(average: 0, count: 0, wantToRead: 12, url: "https://openlibrary.org/works/OL1W"),
            google: nil
        )
        XCTAssertEqual(BookPageCopy.headlineRating(own), BookPageCopy.Headline(average: 4.5, count: 6, source: "Book Worms"))
        let none = BookRatings(bookWorms: BookRatings.BookWorms(ratingsCount: 1, average: nil, readers: 1, moods: [], pace: nil), openLibrary: nil, google: nil)
        XCTAssertNil(BookPageCopy.headlineRating(none))
    }

    private func person(_ n: Int, status: String = "reading", percent: Double = 0, rating: Int? = nil, friend: Bool = true) -> BookPerson {
        BookPerson(
            userId: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))!,
            username: "u\(n)", displayName: "U \(n)", status: status, progressPercent: percent, rating: rating, isFriend: friend
        )
    }

    func testPeopleSortReadersFirstThenFinishedWantsAndDidNotFinish() {
        let want = person(1, status: "want_to_read")
        let done = person(2, status: "finished", percent: 100)
        let rated = person(3, status: "finished", percent: 100, rating: 9)
        let slow = person(4, percent: 10)
        let fast = person(5, percent: 62)
        let dnf = person(6, status: "did_not_finish")
        let sorted = BookPageCopy.sortPeople([want, done, rated, slow, fast, dnf])
        XCTAssertEqual(sorted.map(\.userId), [fast, slow, rated, done, want, dnf].map(\.userId))
    }

    func testPersonLines() {
        XCTAssertEqual(BookPageCopy.personLine(status: "reading", percent: 62.9), "is 62% through")
        XCTAssertEqual(BookPageCopy.personLine(status: "reading", percent: 0), "just started")
        XCTAssertEqual(BookPageCopy.personLine(status: "finished", percent: 100), "finished it")
        XCTAssertEqual(BookPageCopy.personLine(status: "want_to_read", percent: 0), "wants to read it")
        XCTAssertEqual(BookPageCopy.personNote(status: "reading", format: "audiobook"), "Reading · audiobook")
        XCTAssertNil(BookPageCopy.personNote(status: "finished", format: "audiobook"))
    }

    func testPeopleSummaryCountsFriendsAndClubmates() {
        XCTAssertNil(BookPageCopy.peopleSummary([]))
        XCTAssertEqual(BookPageCopy.peopleSummary([person(1)]), "1 friend")
        XCTAssertEqual(BookPageCopy.peopleSummary([person(1), person(2), person(3, friend: false)]), "2 friends and 1 clubmate")
        XCTAssertEqual(BookPageCopy.peopleSummary([person(1, friend: false), person(2, friend: false)]), "2 clubmates")
    }

    func testRatingChipsNameBookWormsThenOpenLibraryAndGoogleOnlyAlone() {
        let all = BookRatings(
            bookWorms: BookRatings.BookWorms(ratingsCount: 6, average: 4.5, readers: 9, moods: [], pace: nil),
            openLibrary: BookRatings.OpenLibrary(average: 3.9, count: 12_431, wantToRead: 40, url: "https://openlibrary.org/works/OL1W"),
            google: BookRatings.Google(average: 3.8, count: 2104, url: nil)
        )
        XCTAssertEqual(BookPageCopy.ratingChips(all).map { "\($0.value) \($0.source)" }, ["4.5 Book Worms", "3.9 Open Library"])
        let googleOnly = BookRatings(
            bookWorms: BookRatings.BookWorms(ratingsCount: 1, average: nil, readers: 1, moods: [], pace: nil),
            openLibrary: BookRatings.OpenLibrary(average: 0, count: 0, wantToRead: 12, url: "https://openlibrary.org/works/OL1W"),
            google: BookRatings.Google(average: 3.8, count: 2104, url: nil)
        )
        XCTAssertEqual(BookPageCopy.ratingChips(googleOnly).map { "\($0.value) \($0.source)" }, ["3.8 Google Books"])
        let none = BookRatings(bookWorms: BookRatings.BookWorms(ratingsCount: 1, average: nil, readers: 1, moods: [], pace: nil), openLibrary: nil, google: nil)
        XCTAssertTrue(BookPageCopy.ratingChips(none).isEmpty)
    }

    func testPeopleFoldLineNamesUpToThreeByFirstName() {
        XCTAssertNil(BookPageCopy.peopleFoldLine([]))
        XCTAssertEqual(BookPageCopy.peopleFoldLine([("Ana Reyes", "reading")]), "Ana is reading it")
        XCTAssertEqual(BookPageCopy.peopleFoldLine([("Ana Reyes", "reading"), ("Priya Shah", "reading")]), "Ana and Priya are reading it")
        XCTAssertEqual(
            BookPageCopy.peopleFoldLine([("Ana Reyes", "reading"), ("Priya Shah", "reading"), ("Leo Martins", "reading")]),
            "Ana, Priya and Leo are reading it"
        )
        XCTAssertEqual(
            BookPageCopy.peopleFoldLine([("Ana", "reading"), ("Priya", "reading"), ("Leo", "reading"), ("Sam", "reading")]),
            "Ana, Priya and 2 more are reading it"
        )
    }

    func testPeopleFoldLineSaysWhatTheyShareOrJustThatTheyHaveIt() {
        XCTAssertEqual(BookPageCopy.peopleFoldLine([("Ana", "finished"), ("Leo", "finished")]), "Ana and Leo have read it")
        XCTAssertEqual(BookPageCopy.peopleFoldLine([("Ana", "want_to_read")]), "Ana wants to read it")
        XCTAssertEqual(BookPageCopy.peopleFoldLine([("Ana", "finished"), ("Leo", "want_to_read")]), "Ana and Leo have it")
        XCTAssertEqual(BookPageCopy.peopleFoldLine([("Ana", "did_not_finish")]), "Ana has it")
    }

    func testReadingSpanCountsDaysInclusiveAndDistinctSittings() {
        XCTAssertEqual(
            BookPageCopy.readingSpan(startedOn: "2026-12-03", finishedOn: "2026-12-13", eventDays: ["2026-12-03", "2026-12-03", "2026-12-08", "2026-12-13"]),
            "Read in 11 days · 3 sittings"
        )
        XCTAssertEqual(BookPageCopy.readingSpan(startedOn: "2026-12-13", finishedOn: "2026-12-13", eventDays: ["2026-12-13"]), "Read in a day")
        XCTAssertNil(BookPageCopy.readingSpan(startedOn: nil, finishedOn: "2026-12-13", eventDays: []))
        XCTAssertNil(BookPageCopy.readingSpan(startedOn: "2026-12-14", finishedOn: "2026-12-13", eventDays: []))
    }

    func testALogEntrySaysItsChapterAndTimeRead() throws {
        XCTAssertEqual(BookPageCopy.logRest(chapter: "Chapter 12", minutes: 25), "Chapter 12 · 25 min")
        XCTAssertEqual(BookPageCopy.logRest(chapter: nil, minutes: 65), "1 hr 5 min")
        XCTAssertEqual(BookPageCopy.logRest(chapter: "Chapter 12", minutes: nil), "Chapter 12")
        XCTAssertEqual(BookPageCopy.logRest(chapter: "", minutes: 0), nil)
        XCTAssertNil(BookPageCopy.logRest(chapter: nil, minutes: nil))
        // The row carries the time read; an entry saved without one still decodes.
        let timed = #"{"id":1,"format":"ebook","percent":42,"page":161,"position_seconds":null,"chapter_label":"Chapter 12","note":null,"created_at":"2026-12-24T10:00:00Z","minutes":25}"#
        let plain = #"{"id":2,"format":"ebook","percent":36,"page":139,"position_seconds":null,"chapter_label":null,"note":null,"created_at":"2026-12-23T10:00:00Z"}"#
        XCTAssertEqual(try JSONDecoder().decode(ProgressEvent.self, from: Data(timed.utf8)).minutes, 25)
        XCTAssertNil(try JSONDecoder().decode(ProgressEvent.self, from: Data(plain.utf8)).minutes)
    }

    func testPagesDelta() {
        XCTAssertEqual(BookPageCopy.pagesDelta(page: 50, previousPage: 28), "+22 pages")
        XCTAssertEqual(BookPageCopy.pagesDelta(page: 12, previousPage: nil), "+12 pages")
        XCTAssertEqual(BookPageCopy.pagesDelta(page: 29, previousPage: 28), "+1 page")
        XCTAssertNil(BookPageCopy.pagesDelta(page: 20, previousPage: 28))
        XCTAssertNil(BookPageCopy.pagesDelta(page: nil, previousPage: 28))
    }

    func testShortDayShowsTheYearOnlyWhenItIsNotThisOne() {
        XCTAssertEqual(BookPageCopy.shortDay("2026-12-13", today: "2026-12-20"), "Dec 13")
        XCTAssertEqual(BookPageCopy.shortDay("2019-03-03", today: "2026-12-20"), "Mar 3, 2019")
    }

    func testMeetingNoteProjectsTheReadersPace() {
        let utc = TimeZone(identifier: "UTC")!
        let meeting = ISO8601DateFormatter().date(from: "2026-12-18T19:00:00Z")!
        XCTAssertEqual(
            BookPageCopy.meetingNote(percentPerDay: 4, percent: 42, today: "2026-12-13", meeting: meeting, timeZone: utc),
            "you'll be about 62% in"
        )
        XCTAssertEqual(
            BookPageCopy.meetingNote(percentPerDay: 20, percent: 42, today: "2026-12-13", meeting: meeting, timeZone: utc),
            "you'll have finished by then"
        )
        XCTAssertNil(BookPageCopy.meetingNote(percentPerDay: nil, percent: 42, today: "2026-12-13", meeting: meeting, timeZone: utc))
    }

    func testLayoutByWidth() {
        XCTAssertEqual(BookPageLayout(width: 382), .single)        // folded Duo, beside the status column
        XCTAssertEqual(BookPageLayout(width: 669), .twoCards)      // unfolded Duo, upright
        XCTAssertEqual(BookPageLayout(width: 867), .sideBySide(twoCards: false)) // unfolded Duo, sideways
        XCTAssertEqual(BookPageLayout(width: 1366), .sideBySide(twoCards: true))
        // Accessibility text sizes keep the header on top and the cards wide.
        XCTAssertEqual(BookPageLayout(width: 912, largeText: true), .single)     // iPad Pro 13-inch, upright
        XCTAssertEqual(BookPageLayout(width: 1229, largeText: true), .twoCards)  // iPad Pro 13-inch, sideways
        XCTAssertEqual(BookPageLayout(width: 382, largeText: true), .single)
    }

    func testDetailsDecodeFromTheWebsite() throws {
        let json = #"{"description":"A Victorian inventor travels far into the future.","descriptionSource":"open_library","genres":[{"slug":"science-fiction","label":"Science fiction"}],"publishedYear":1895,"pageCount":118,"audioSeconds":null}"#
        let details = try JSONDecoder().decode(BookDetails.self, from: Data(json.utf8))
        XCTAssertEqual(details.genres.map(\.label), ["Science fiction"])
        XCTAssertEqual(details.sourceLabel, "Open Library")
        XCTAssertTrue(details.hasAbout)
        XCTAssertNil(details.audioSeconds)
        // An older website sends no link: the credit is plain words.
        XCTAssertNil(details.descriptionUrl)
        XCTAssertEqual(details.descriptionCredit.map { String($0.characters) }, "From Open Library")
        XCTAssertFalse(details.descriptionCredit?.runs.contains { $0.link != nil } ?? true)
    }

    func testDescriptionCreditLinksToTheBookAtItsCatalog() throws {
        let json = #"{"description":"A Victorian inventor travels far into the future.","descriptionSource":"google_books","descriptionUrl":"https://books.google.com/books?id=abc_123","genres":[],"publishedYear":null,"pageCount":null,"audioSeconds":null}"#
        let details = try JSONDecoder().decode(BookDetails.self, from: Data(json.utf8))
        let credit = try XCTUnwrap(details.descriptionCredit)
        XCTAssertEqual(String(credit.characters), "From Google Books")
        let linked = credit.runs.first { $0.link != nil }
        XCTAssertEqual(linked?.link?.absoluteString, "https://books.google.com/books?id=abc_123")
        XCTAssertEqual(linked.map { String(credit[$0.range].characters) }, "Google Books")
    }

    func testPersonDecodesNumericProgressAsText() throws {
        let json = #"[{"user_id":"00000000-0000-4000-8000-000000000002","username":"priya","display_name":"Priya","avatar_url":null,"status":"reading","progress_percent":"55.50","format":"ebook","rating":null,"is_friend":true,"updated_at":"2026-12-12T10:00:00Z"}]"#
        let people = try JSONDecoder().decode([BookPerson].self, from: Data(json.utf8))
        XCTAssertEqual(people.first?.progressPercent, 55.5)
        XCTAssertEqual(people.first?.isFriend, true)
    }
}
