import XCTest
@testable import Aurora

/// Saved quotes: tidying, placing, wording and reading what the database sends.
/// Same cases as src/domain/quotes.test.ts.
final class QuotesTests: XCTestCase {
    private let chapter = Chapters.Chapter(index: 11, title: "Chapter 12", startPercent: 40, endPercent: 44.2)

    func testCleanClosesUpSpacesAndKeepsParagraphs() {
        XCTAssertEqual(QuoteCopy.clean("  One   two.\n\n  Three\tfour.  "), "One two.\nThree four.")
    }

    func testCleanDropsSoftHyphensAndZeroWidthCharacters() {
        XCTAssertEqual(QuoteCopy.clean("im\u{00AD}measur\u{200B}able"), "immeasurable")
    }

    func testCleanTakesOffOnePairOfQuotationMarksAroundTheWholePassage() {
        XCTAssertEqual(QuoteCopy.clean("\u{201C}The House is valuable.\u{201D}"), "The House is valuable.")
        XCTAssertEqual(QuoteCopy.clean("\"Plain marks\""), "Plain marks")
    }

    func testCleanLeavesSpeechInsideThePassageAlone() {
        let speech = "\u{201C}Hello,\u{201D} she said. \u{201C}Goodbye.\u{201D}"
        XCTAssertEqual(QuoteCopy.clean(speech), speech)
    }

    func testPageBecomesAPercentWhenTheLengthIsKnown() {
        XCTAssertEqual(QuoteCopy.resolvePlace(percent: nil, page: 68, totalPages: 272, chapter: nil), .init(percent: 25, label: "p. 68"))
        XCTAssertEqual(QuoteCopy.resolvePlace(percent: nil, page: 500, totalPages: 272, chapter: nil), .init(percent: 100, label: "p. 500"))
    }

    func testPlaceNamesTheChapterWhenOneWasPicked() {
        XCTAssertEqual(QuoteCopy.resolvePlace(percent: nil, page: 68, totalPages: 272, chapter: chapter), .init(percent: 25, label: "Chapter 12"))
        XCTAssertEqual(QuoteCopy.resolvePlace(percent: 41.5, page: nil, totalPages: nil, chapter: chapter), .init(percent: 41.5, label: "Chapter 12"))
    }

    func testChapterOnlyQuoteSitsAtTheChaptersEndNeverEarly() {
        XCTAssertEqual(QuoteCopy.resolvePlace(percent: nil, page: nil, totalPages: nil, chapter: chapter), .init(percent: 45, label: "Chapter 12"))
    }

    func testPageStaysALabelWhenItCantBecomeAPercent() {
        XCTAssertEqual(QuoteCopy.resolvePlace(percent: nil, page: 68, totalPages: nil, chapter: nil), .init(percent: nil, label: "p. 68"))
        XCTAssertEqual(QuoteCopy.resolvePlace(percent: 30, page: 68, totalPages: nil, chapter: nil), .init(percent: 30, label: "p. 68"))
    }

    func testNoPlaceWhenNothingWasGiven() {
        XCTAssertEqual(QuoteCopy.resolvePlace(percent: nil, page: nil, totalPages: nil, chapter: nil), .init(percent: nil, label: nil))
    }

    func testPlaceText() {
        XCTAssertEqual(QuoteCopy.placeText(percent: 34.6, label: "Chapter 12"), "Chapter 12 · 34%")
        XCTAssertEqual(QuoteCopy.placeText(percent: 34.6, label: nil), "34%")
        XCTAssertEqual(QuoteCopy.placeText(percent: 0, label: nil), "Start")
        XCTAssertEqual(QuoteCopy.placeText(percent: 100, label: nil), "The end")
        XCTAssertEqual(QuoteCopy.placeText(percent: nil, label: "p. 12"), "p. 12")
        XCTAssertNil(QuoteCopy.placeText(percent: nil, label: nil))
    }

    func testLockedMessages() {
        XCTAssertNil(QuoteCopy.lockedMessage(count: 0))
        XCTAssertEqual(QuoteCopy.lockedMessage(count: 1, next: 40.2), "1 quote from further on, the next at 41%. Keep reading to unlock it.")
        XCTAssertEqual(QuoteCopy.lockedMessage(count: 3), "3 quotes from further on. Keep reading to unlock them.")
        XCTAssertNil(QuoteCopy.lockedProfileMessage(count: 0))
        XCTAssertEqual(QuoteCopy.lockedProfileMessage(count: 1), "1 more is from further on in a book you're reading.")
        XCTAssertEqual(QuoteCopy.lockedProfileMessage(count: 2), "2 more are from further on in books you're reading.")
    }

    func testShareText() {
        XCTAssertEqual(
            QuoteCopy.shareText("Beware.", title: "Frankenstein", authors: ["Mary Shelley", "Someone Else"]),
            "\u{201C}Beware.\u{201D}\nMary Shelley, Frankenstein"
        )
        XCTAssertEqual(QuoteCopy.shareText("Beware.", title: ""), "\u{201C}Beware.\u{201D}")
    }

    func testAQuoteGoesOutWithALinkToItsBook() throws {
        let id = try XCTUnwrap(UUID(uuidString: "3F2B8C1E-9A4D-4E7B-8C2A-1D5E6F7A8B9C"))
        let link = "https://bookworms.live/books/3f2b8c1e-9a4d-4e7b-8c2a-1d5e6f7a8b9c"
        XCTAssertEqual(QuoteCopy.withLink("Beware.", bookId: id), "Beware.\n\n\(link)")
        XCTAssertEqual(QuoteCopy.link(bookId: id).absoluteString, link)
        // Whoever has the app lands on the book in it.
        XCTAssertEqual(DeepLinks.route(for: QuoteCopy.link(bookId: id)), .book(id))
        // A file that isn't in the library still brings people to Book Worms.
        XCTAssertEqual(QuoteCopy.link(bookId: nil), AppConfig.webURL)
    }

    func testProblemWantsAPassageWithinTheCapWithAPlaceUnlessPrivate() {
        XCTAssertNotNil(QuoteCopy.problem(body: "", percent: 10, onlyMe: false))
        XCTAssertNotNil(QuoteCopy.problem(body: String(repeating: "x", count: 1001), percent: 10, onlyMe: false))
        XCTAssertNil(QuoteCopy.problem(body: String(repeating: "x", count: 1000), percent: 10, onlyMe: false))
        XCTAssertEqual(QuoteCopy.problem(body: "Fine.", percent: nil, onlyMe: false)?.contains("where in the book"), true)
        XCTAssertNil(QuoteCopy.problem(body: "Fine.", percent: nil, onlyMe: true))
        XCTAssertNil(QuoteCopy.problem(body: "Fine.", percent: 0, onlyMe: false))
    }

    func testSplitSeparatesYoursFromOtherPeoples() {
        let quotes = [SavedQuote(body: "a", mine: true), SavedQuote(body: "b", mine: false), SavedQuote(body: "c", mine: true)]
        let split = QuoteCopy.split(quotes)
        XCTAssertEqual(split.mine.map(\.body), ["a", "c"])
        XCTAssertEqual(split.others.map(\.body), ["b"])
    }

    func testPageNumbers() {
        XCTAssertEqual(QuoteCopy.page(inLabel: "p. 214"), 214)
        XCTAssertNil(QuoteCopy.page(inLabel: "Chapter 12"))
        XCTAssertNil(QuoteCopy.page(inLabel: nil))
        XCTAssertEqual(QuoteCopy.page(at: 25, totalPages: 272), 68)
        XCTAssertEqual(QuoteCopy.page(at: 0, totalPages: 272), 1)
    }

    func testReaderPercentIsKeptToTwoDecimalsInsideTheBook() {
        XCTAssertEqual(QuoteCopy.readerPercent(atEnd: 34.27), 34.27)
        XCTAssertEqual(QuoteCopy.readerPercent(atEnd: 120), 100)
        XCTAssertEqual(QuoteCopy.readerPercent(atEnd: -3), 0)
    }

    // MARK: What the database sends

    func testReadsABookPagesQuotes() throws {
        let json = """
        {"viewer":"reading","locked_count":2,"next_locked_percent":61.5,"quotes":[
          {"id":"11111111-1111-4111-8111-111111111111","user_id":"22222222-2222-4222-8222-222222222222",
           "book_id":"33333333-3333-4333-8333-333333333333","username":"sam","display_name":"Sam","avatar_url":null,
           "body":"The Beauty of the House is immeasurable.","note":null,"percent":12.5,"place_label":"Part 1",
           "visibility":"shelf","pinned":true,"source":"manual","created_at":"2026-12-14T00:00:00+00:00",
           "mine":false,"covered":true}
        ]}
        """
        let data = try JSONDecoder().decode(BookQuotes.self, from: Data(json.utf8))
        XCTAssertEqual(data.viewer, "reading")
        XCTAssertEqual(data.lockedCount, 2)
        XCTAssertEqual(data.nextLockedPercent, 61.5)
        let quote = try XCTUnwrap(data.quotes.first)
        XCTAssertEqual(quote.displayName, "Sam")
        XCTAssertEqual(quote.percent, 12.5)
        XCTAssertTrue(quote.pinned)
        XCTAssertFalse(quote.mine)
        XCTAssertTrue(quote.covered)
        XCTAssertFalse(quote.isPrivate)
    }

    func testReadsTheReadersOwnRows() throws {
        // A row of the quotes table: no mine/covered, a pinned_at time, the percent as text.
        let json = """
        [{"id":"11111111-1111-4111-8111-111111111111","user_id":"22222222-2222-4222-8222-222222222222",
          "book_id":"33333333-3333-4333-8333-333333333333","body":"Mine.","note":"A note","percent":"40.25",
          "place_label":null,"visibility":"private","pinned_at":null,"source":"reader","created_at":"2026-12-14T00:00:00+00:00"}]
        """
        let quote = try XCTUnwrap(JSONDecoder().decode([SavedQuote].self, from: Data(json.utf8)).first)
        XCTAssertTrue(quote.mine)
        XCTAssertFalse(quote.covered)
        XCTAssertFalse(quote.pinned)
        XCTAssertTrue(quote.isPrivate)
        XCTAssertEqual(quote.percent, 40.25)
        XCTAssertEqual(quote.source, "reader")
    }

    func testReadsAProfilesQuotesAndAnEmptyAnswer() throws {
        let json = """
        {"total":4,"locked_count":1,"quotes":[
          {"id":"11111111-1111-4111-8111-111111111111","user_id":"22222222-2222-4222-8222-222222222222",
           "book_id":"33333333-3333-4333-8333-333333333333","book_title":"Piranesi","book_authors":["Susanna Clarke"],
           "book_cover_url":null,"body":"A line.","note":null,"percent":null,"place_label":null,"visibility":"private",
           "pinned":false,"source":"manual","created_at":"2026-12-14T00:00:00+00:00","mine":true,"covered":false}
        ]}
        """
        let data = try JSONDecoder().decode(ReaderQuotes.self, from: Data(json.utf8))
        XCTAssertEqual(data.total, 4)
        XCTAssertEqual(data.lockedCount, 1)
        XCTAssertEqual(data.quotes.first?.bookTitle, "Piranesi")
        XCTAssertNil(data.quotes.first?.percent)
        let empty = try JSONDecoder().decode(ReaderQuotes.self, from: Data("{}".utf8))
        XCTAssertTrue(empty.quotes.isEmpty)
        XCTAssertEqual(empty.total, 0)
    }

    func testEditingADraftKeepsTheQuotesPlaceAndPrivacy() {
        let quote = SavedQuote(body: "A line.", note: "Why", percent: 40.25, placeLabel: "Chapter 12", visibility: "private", source: "reader")
        let draft = QuoteDraft.editing(quote, title: "Piranesi", totalPages: 272)
        XCTAssertEqual(draft.quoteId, quote.id)
        XCTAssertEqual(draft.percent, 40.25)
        XCTAssertEqual(draft.placeLabel, "Chapter 12")
        XCTAssertTrue(draft.onlyMe)
        XCTAssertEqual(draft.source, "reader")
        XCTAssertNil(QuoteDraft.new(bookId: quote.bookId, title: "Piranesi", startPercent: nil, totalPages: nil).quoteId)
    }

    // MARK: Posting to a club

    func testCommentBodyPutsTheNoteInItsOwnParagraph() {
        XCTAssertEqual(QuoteCopy.commentBody("Beware."), "\u{201C}Beware.\u{201D}")
        XCTAssertEqual(QuoteCopy.commentBody("Beware.", note: "  "), "\u{201C}Beware.\u{201D}")
        XCTAssertEqual(
            QuoteCopy.commentBody("Beware.\nI am fearless.", note: " Chills. "),
            "\u{201C}Beware.\nI am fearless.\u{201D}\n\nChills."
        )
    }

    func testPostableClubsPutCurrentReadsFirstAndLeaveOutUpNext() {
        func club(_ name: String, _ status: String) -> BookClubContext {
            BookClubContext(clubBookId: UUID(), clubId: UUID(), clubName: name, status: status)
        }
        let clubs = [club("Finished A", "finished"), club("Up next", "upcoming"), club("Now", "current"), club("Finished B", "finished")]
        XCTAssertEqual(QuoteCopy.postableClubs(clubs).map(\.clubName), ["Now", "Finished A", "Finished B"])
    }

    // MARK: Share card (same cases as src/domain/quote-card.test.ts)

    private let sentence = "Nothing is so painful to the human mind as a great and sudden change. "

    private func passage(_ times: Int) -> String {
        String(repeating: sentence, count: times).trimmingCharacters(in: .whitespaces)
    }

    func testCardGivesAShortLineTheLargestTypeAndShrinksAsItGrows() throws {
        XCTAssertEqual(QuoteCard.fontSize(for: "Beware; for I am fearless, and therefore powerful.", shape: .square), 76)
        let short = try XCTUnwrap(QuoteCard.fontSize(for: passage(2), shape: .square))
        let long = try XCTUnwrap(QuoteCard.fontSize(for: passage(8), shape: .square))
        XCTAssertLessThan(long, short)
    }

    func testCardStopsAtAFloorAndTheTallOneHoldsMore() {
        XCTAssertNil(QuoteCard.fontSize(for: passage(14), shape: .square))
        XCTAssertNotNil(QuoteCard.fontSize(for: passage(14), shape: .tall))
        XCTAssertGreaterThan(QuoteCard.capacity(.tall), QuoteCard.capacity(.square))
        // Anything a quote can hold fits the tall card.
        XCTAssertNotNil(QuoteCard.fontSize(for: String(String(repeating: sentence, count: 15).prefix(1000)), shape: .tall))
    }

    func testCardCountsEachParagraphsOwnLines() throws {
        let oneBlock = try XCTUnwrap(QuoteCard.fontSize(for: String(repeating: "a", count: 120), shape: .square))
        let manyLines = try XCTUnwrap(QuoteCard.fontSize(for: Array(repeating: "Short line.", count: 12).joined(separator: "\n"), shape: .square))
        XCTAssertLessThan(manyLines, oneBlock)
    }

    func testCardProblemAndFileName() {
        XCTAssertNil(QuoteCard.problem(body: "Beware.", shape: .square))
        XCTAssertTrue(QuoteCard.problem(body: passage(14), shape: .square)?.contains("Try the tall one") == true)
        XCTAssertTrue(QuoteCard.problem(body: "  ", shape: .tall)?.contains("no passage") == true)
        XCTAssertEqual(QuoteCard.fileName(title: "Frankenstein; or, The Modern Prometheus"), "frankenstein-or-the-modern-prometheus-quote.png")
        XCTAssertEqual(QuoteCard.fileName(title: ""), "book-quote.png")
    }
}
