import XCTest
@testable import Aurora

/// Mirrors src/domain/profile-showcase.test.ts.
final class ProfileShowcaseTests: XCTestCase {
    private func decode(_ json: String) throws -> ProfileSpace {
        try JSONDecoder().decode(ProfileSpace.self, from: Data(json.utf8))
    }

    func testStartsAPageInTheUsualOrderWithNothingHidden() {
        let panels = ProfileShowcaseRules.resolvePanels(order: [], hidden: [])
        XCTAssertEqual(panels.order, ProfilePanel.allCases)
        XCTAssertEqual(panels.visible, ProfilePanel.allCases)
        let stored = ProfileShowcaseRules.panelsToStore(panels)
        XCTAssertTrue(stored.order.isEmpty)
        XCTAssertTrue(stored.hidden.isEmpty)
    }

    func testKeepsTheOwnersOrderAndDropsWhatItDoesntKnow() {
        let panels = ProfileShowcaseRules.resolvePanels(order: ["quotes", "top_books", "quotes", "playlist"], hidden: ["guestbook", "nope"])
        XCTAssertEqual(panels.order.first, .quotes)
        XCTAssertLessThan(panels.order.firstIndex(of: .quotes)!, panels.order.firstIndex(of: .topBooks)!)
        XCTAssertEqual(panels.order.count, ProfilePanel.allCases.count)
        XCTAssertEqual(Set(panels.order).count, ProfilePanel.allCases.count)
        XCTAssertEqual(panels.hidden, [.guestbook])
        XCTAssertFalse(panels.visible.contains(.guestbook))
        XCTAssertEqual(ProfileShowcaseRules.panelsToStore(panels).order, panels.order.map(\.rawValue))
    }

    func testAPanelAddedSinceThePageWasArrangedFollowsItsUsualNeighbor() {
        // A page arranged before the reader portrait existed: every panel of the time, reading moved up.
        let before = ["reading", "theme_book", "top_books", "favorites", "prompts", "achievements", "review", "shelf", "bookcase", "quotes", "guestbook"]
        XCTAssertEqual(ProfileShowcaseRules.resolvePanels(order: before, hidden: []).order.map(\.rawValue), ["reading", "portrait"] + before.dropFirst())
        // The usual first panel has nothing to follow: it goes last, and the owner's first stays first.
        let headless = ProfileShowcaseRules.resolvePanels(order: before.filter { $0 != "theme_book" }, hidden: []).order
        XCTAssertEqual(Array(headless.prefix(2)), [.reading, .portrait])
        XCTAssertEqual(headless.last, .themeBook)
    }

    func testSameKeysAsTheWebsiteAndTheDatabase() {
        XCTAssertEqual(ProfilePanel.allCases.map(\.rawValue),
                       ["theme_book", "top_books", "favorites", "prompts", "reading", "portrait", "achievements", "review", "shelf", "bookcase", "quotes", "guestbook"])
        XCTAssertEqual(ProfilePrompt.allCases.map(\.rawValue),
                       ["comfort_read", "gift", "changed_me", "hot_take", "underrated", "reread", "cried", "up_late", "character", "where", "snack", "next"])
        XCTAssertEqual(ProfilePrompt.gift.label, "The book I give everyone")
    }

    func testSplitsThePageForAHalfOpenDuoAtTheFirstLongPanel() {
        let usual = ProfileShowcaseRules.columns(ProfilePanel.allCases)
        XCTAssertEqual(usual.leading.last, .shelf)
        XCTAssertEqual(usual.trailing, [.bookcase, .quotes, .guestbook])
        let quotesFirst = ProfileShowcaseRules.columns([.quotes, .topBooks, .bookcase])
        XCTAssertTrue(quotesFirst.leading.isEmpty)
        XCTAssertEqual(quotesFirst.trailing, [.quotes, .topBooks, .bookcase])
        // No long panel on the page: the second column takes the back half.
        let short = ProfileShowcaseRules.columns([.topBooks, .favorites, .prompts])
        XCTAssertEqual(short.leading, [.topBooks, .favorites])
        XCTAssertEqual(short.trailing, [.prompts])
    }

    func testTidiesFavoriteNames() {
        XCTAssertEqual(ProfileShowcaseRules.cleanNames(["  Ursula K.   Le Guin ", "ursula k. le guin", "", "Susanna Clarke"]),
                       ["Ursula K. Le Guin", "Susanna Clarke"])
        XCTAssertEqual(ProfileShowcaseRules.cleanNames(["a", "b", "c", "d", "e", "f"]).count, 5)
        XCTAssertEqual(ProfileShowcaseRules.cleanNames([String(repeating: "x", count: 80)]).first?.count, 60)
    }

    func testKeepsUpToThreeAnswers() {
        let cleaned = ProfileShowcaseRules.cleanPrompts([
            PromptAnswer(key: .comfortRead, answer: "  The   Hobbit "),
            PromptAnswer(key: .hotTake, answer: " "),
            PromptAnswer(key: .comfortRead, answer: "Again"),
            PromptAnswer(key: .gift, answer: "Piranesi"),
            PromptAnswer(key: .next, answer: "Dune"),
            PromptAnswer(key: .snack, answer: "Tea"),
        ])
        XCTAssertEqual(cleaned, [
            PromptAnswer(key: .comfortRead, answer: "The Hobbit"),
            PromptAnswer(key: .gift, answer: "Piranesi"),
            PromptAnswer(key: .next, answer: "Dune"),
        ])
    }

    func testSuggestsTheNamesThatComeUpMost() {
        let authors = ["Brandon Sanderson", "Susanna Clarke", "Brandon Sanderson", "N. K. Jemisin", "susanna clarke", "Brandon Sanderson"]
        XCTAssertEqual(ProfileShowcaseRules.suggestNames(authors, chosen: ["n. k. jemisin"]), ["Brandon Sanderson", "Susanna Clarke"])
        XCTAssertEqual(ProfileShowcaseRules.suggestNames(authors, chosen: [], limit: 1), ["Brandon Sanderson"])
    }

    func testCutsALongReviewAtAWord() {
        let short = ProfileShowcaseRules.reviewExcerpt("Short and sweet.")
        XCTAssertEqual(short.text, "Short and sweet.")
        XCTAssertFalse(short.cut)
        let long = ProfileShowcaseRules.reviewExcerpt(String(repeating: "word ", count: 300))
        XCTAssertTrue(long.cut)
        XCTAssertLessThanOrEqual(long.text.count, 601)
        XCTAssertTrue(long.text.hasSuffix("word\u{2026}"))
        XCTAssertEqual(ProfileShowcaseRules.shelfCount(1), "1 book")
        XCTAssertEqual(ProfileShowcaseRules.shelfCount(12), "12 books")
    }

    func testReadsTheShowcaseFieldsProfileSpaceReturns() throws {
        let s = try decode(#"""
        {"theme":{},
         "panels":{"order":["favorites"],"hidden":["quotes"]},
         "favorites":{"authors":["Susanna Clarke"],"series":["Earthsea"]},
         "prompts":[{"key":"gift","answer":"Piranesi"},{"key":"favorite_color","answer":"Blue"}],
         "featured_review":{"id":"6f1f2a3b-0000-4000-8000-000000000001","title":"Dune","authors":["Frank Herbert"],"cover_url":null,"rating":9,"review":"Sand.","has_spoilers":true},
         "featured_shelf":{"id":"6f1f2a3b-0000-4000-8000-000000000002","name":"Cozy","description":"","count":14,
                           "books":[{"id":"6f1f2a3b-0000-4000-8000-000000000003","title":"Emma","authors":[],"cover_url":null},{"nope":1}]}}
        """#)
        XCTAssertEqual(s.panels.order.first, .favorites)
        XCTAssertEqual(s.panels.hidden, [.quotes])
        XCTAssertEqual(s.favorites, Favorites(authors: ["Susanna Clarke"], series: ["Earthsea"]))
        XCTAssertEqual(s.prompts, [PromptAnswer(key: .gift, answer: "Piranesi")])
        XCTAssertEqual(s.featuredReview?.book.title, "Dune")
        XCTAssertEqual(s.featuredReview?.rating, 9)
        XCTAssertEqual(s.featuredReview?.hasSpoilers, true)
        XCTAssertEqual(s.featuredShelf?.name, "Cozy")
        XCTAssertNil(s.featuredShelf?.description)
        XCTAssertEqual(s.featuredShelf?.count, 14)
        XCTAssertEqual(s.featuredShelf?.books.map(\.title), ["Emma"])
    }

    func testAPageFromBeforeTheMigrationShowsNothingNew() throws {
        let s = try decode(#"{"theme":{},"top_books":[]}"#)
        XCTAssertEqual(s.panels, PagePanels())
        XCTAssertEqual(s.favorites, Favorites())
        XCTAssertTrue(s.prompts.isEmpty)
        XCTAssertNil(s.featuredReview)
        XCTAssertNil(s.featuredShelf)
        // A review without words isn't featured.
        let blank = try decode(#"{"theme":{},"featured_review":{"id":"6f1f2a3b-0000-4000-8000-000000000001","title":"Dune","review":" "}}"#)
        XCTAssertNil(blank.featuredReview)
    }
}
