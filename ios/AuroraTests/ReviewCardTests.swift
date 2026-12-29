import XCTest
@testable import Aurora

/// Reviews friends can answer: the words around them, and reading what the database hands back.
/// Mirrors src/domain/reviews.test.ts.
final class ReviewCardTests: XCTestCase {
    private func verb(status: String = "finished", rating: Int? = 8, review: String? = "Loved it", finishedOn: String? = "2026-12-10") -> String {
        ReviewAnswers.verb(status: status, rating: rating, review: review, finishedOn: finishedOn, at: "2026-12-11T09:00:00Z")
    }

    func testSaysFinishedForABookFinishedThatWeek() {
        XCTAssertEqual(verb(), "finished")
        XCTAssertEqual(verb(rating: nil, review: nil), "finished")
    }

    func testSaysReviewedOrRatedForAnOlderBook() {
        XCTAssertEqual(verb(finishedOn: "2026-06-01"), "reviewed")
        XCTAssertEqual(verb(review: nil, finishedOn: nil), "rated")
        // Stars on a book they're still in.
        XCTAssertEqual(verb(status: "reading", review: nil, finishedOn: nil), "rated")
    }

    func testSaysWhenTheyPutItDownAndFallsBackToFinished() {
        XCTAssertEqual(verb(status: "did_not_finish"), "didn't finish")
        XCTAssertEqual(verb(rating: nil, review: nil, finishedOn: nil), "finished")
    }

    func testNamesWhatACheerOrAReplyIsAbout() {
        XCTAssertEqual(ReviewAnswers.part(review: "Loved it", rating: 8), .review)
        XCTAssertEqual(ReviewAnswers.part(review: nil, rating: 8), .rating)
        XCTAssertEqual(ReviewAnswers.part(review: nil, rating: nil), .finish)
        XCTAssertEqual(ReviewAnswers.part(review: "", rating: nil), .finish)
        XCTAssertEqual(ReviewAnswers.partWord("rating"), "rating")
        XCTAssertEqual(ReviewAnswers.partWord("finish"), "finish")
        XCTAssertEqual(ReviewAnswers.partWord(nil), "review")
        XCTAssertEqual(ReviewAnswers.partWord("???"), "review")
    }

    func testLabelsTheReplyButton() {
        XCTAssertEqual(ReviewAnswers.replyLabel(0), "Reply")
        XCTAssertEqual(ReviewAnswers.replyLabel(1), "1 reply")
        XCTAssertEqual(ReviewAnswers.replyLabel(12), "12 replies")
    }

    func testCoversAReviewWhileYouArePartwayThrough() {
        XCTAssertEqual(ReviewAnswers.shieldText(percent: Percent.text(41.5), firstName: "Maya", hasWords: true),
                       "You're 41% through this one. Maya's review and its replies wait until you finish.")
        XCTAssertEqual(ReviewAnswers.shieldText(percent: "41%", firstName: "Maya", hasWords: false),
                       "You're 41% through this one. The replies wait until you finish.")
        XCTAssertEqual(ReviewAnswers.waitsText(firstName: "Maya"), "You're reading this together. What Maya thought opens when you finish too.")
    }

    func testPutsTheDatabasesRefusalsInWords() {
        XCTAssertEqual(ReviewAnswers.replyError(message: "review_reply_rate_limit"), "You've written a lot of replies today. Try again tomorrow.")
        XCTAssertEqual(ReviewAnswers.replyError(message: "review not found"), "That review isn't there anymore.")
        XCTAssertEqual(ReviewAnswers.replyError(message: #"new row violates check constraint "review_replies_body_length""#), "Replies can be 1000 characters at most.")
        XCTAssertEqual(ReviewAnswers.replyError(message: nil), "Couldn't post your reply. Try again.")
    }

    func testMoodsAndPaceOnOneLine() {
        XCTAssertEqual(ReviewAnswers.tags(moods: ["mysterious", "hopeful"], pace: "medium"), "Mysterious · hopeful · medium pace")
        XCTAssertEqual(ReviewAnswers.tags(moods: [], pace: "fast"), "Fast pace")
        XCTAssertNil(ReviewAnswers.tags(moods: [], pace: nil))
    }

    // MARK: Cards from the database

    private let maya = "00000000-0000-4000-8000-0000000000a1"
    private let sam = "00000000-0000-4000-8000-0000000000a2"
    private let copy = "00000000-0000-4000-8000-0000000000c1"

    private func row(user: Bool = true, book: Bool = true, more: String = "") -> String {
        let userJSON = user ? #"{"id":"\#(maya)","username":"maya","display_name":"Maya Okafor","avatar_url":null}"# : "null"
        let bookJSON = book ? #"{"id":"00000000-0000-4000-8000-0000000000b1","title":"Piranesi","authors":["Susanna Clarke"],"cover_url":null}"# : "null"
        return #"{"id":"\#(copy)","user":\#(userJSON),"book":\#(bookJSON),"status":"finished","rating":9,"review":null,"review_has_spoilers":false,"moods":null,"pace":null,"finished_on":null,"at":"2026-12-11T09:00:00+00:00","waits":false,"my_percent":41.50,"cheers":null,"reply_count":2,"last_reply":null\#(more)}"#
    }

    func testFillsInWhatIsEmpty() throws {
        let cards = ReviewCard.decodeList(Data("[\(row())]".utf8))
        let card = try XCTUnwrap(cards.first)
        XCTAssertEqual(card.rating, 9)
        XCTAssertEqual(card.myPercent, 41.5)
        XCTAssertEqual(card.moods, [])
        XCTAssertTrue(card.cheers.isEmpty)
        XCTAssertEqual(card.replyCount, 2)
        XCTAssertFalse(card.waits)
        XCTAssertFalse(card.hasWords)
        XCTAssertNil(card.lastReply)
    }

    func testDropsACardWhoseReaderOrBookDidNotComeWithIt() {
        let json = "[\(row()),\(row(user: false)),\(row(book: false)),null,\"x\"]"
        XCTAssertEqual(ReviewCard.decodeList(Data(json.utf8)).count, 1)
        XCTAssertTrue(ReviewCard.decodeList(Data("null".utf8)).isEmpty)
    }

    func testACheerShowsBeforeTheServerAnswers() throws {
        let card = try XCTUnwrap(ReviewCard.decodeList(Data("[\(row())]".utf8)).first)
        let me = try XCTUnwrap(UUID(uuidString: sam))
        let given = card.cheered(.fire, by: me, given: true)
        XCTAssertEqual(given.cheers.count, 1)
        // Twice is still one.
        XCTAssertEqual(given.cheered(.fire, by: me, given: true).cheers.count, 1)
        XCTAssertTrue(given.cheered(.fire, by: me, given: false).cheers.isEmpty)
        XCTAssertEqual(CheerCount.tally(given.cheers, viewer: me).first { $0.cheer == .fire }?.mine, true)
    }

    func testReadsAThreadAndLeavesOutAReplyWithNoWriter() throws {
        let reply = #"{"id":"00000000-0000-4000-8000-0000000000d1","author":{"id":"\#(sam)","username":"sam","display_name":"Sam Rivera","avatar_url":null},"body":"Same here","created_at":"2026-12-12T09:00:00+00:00"}"#
        let lost = #"{"id":"00000000-0000-4000-8000-0000000000d2","author":null,"body":"?","created_at":"2026-12-12T10:00:00+00:00"}"#
        let thread = try XCTUnwrap(ReviewThread.decode(Data(#"{"review":\#(row()),"replies":[\#(reply),\#(lost)]}"#.utf8)))
        XCTAssertEqual(thread.review.user.displayName, "Maya Okafor")
        XCTAssertEqual(thread.replies.map(\.body), ["Same here"])
        // Gone, or not yours to see.
        XCTAssertNil(ReviewThread.decode(Data("null".utf8)))
    }

    // MARK: Notifications

    func testNotificationsReadLikeTheWebsite() throws {
        func note(_ kind: String, _ data: String) throws -> AppNotification {
            try JSONDecoder().decode(AppNotification.self, from: Data(#"{"id":"00000000-0000-4000-8000-0000000000d1","kind":"\#(kind)","club_id":null,"subject_id":"\#(copy)","data":\#(data),"created_at":"2026-12-15T10:00:00+00:00","updated_at":"2026-12-15T10:00:00+00:00","read_at":null}"#.utf8))
        }
        let review = AppNotification.Destination.review(try XCTUnwrap(UUID(uuidString: copy)))
        let base = #""user_book_id":"\#(copy)","book_title":"Piranesi","part":"review","reviewer_id":"\#(maya)","reviewer_name":"Maya","snippet":"Same here""#

        let yours = try note("review_reply", #"{"actor_name":"Sam","actor_ids":["\#(sam)"],\#(base),"yours":true}"#)
        XCTAssertEqual(yours.text().title, "Sam replied to your review of Piranesi")
        XCTAssertEqual(yours.text().body, "Same here")
        XCTAssertEqual(yours.destination, review)

        let several = try note("review_reply", #"{"actor_name":"Sam","actor_ids":["\#(sam)","jo","ana"],"count":3,"user_book_id":"\#(copy)","book_title":"Piranesi","part":"finish","yours":true,"snippet":"Same here"}"#)
        XCTAssertEqual(several.text().title, "Sam and 2 others replied to your finish of Piranesi")
        XCTAssertNil(several.text().body)

        // Somebody else who wrote in the thread hears whose review it is.
        let also = try note("review_reply", #"{"actor_name":"Sam","actor_ids":["\#(sam)"],\#(base),"yours":false}"#)
        XCTAssertEqual(also.text().title, "Sam also replied to Maya's review of Piranesi")
        let theirs = try note("review_reply", #"{"actor_name":"Maya","actor_ids":["\#(maya)"],\#(base),"yours":false}"#)
        XCTAssertEqual(theirs.text().title, "Maya replied on their review of Piranesi")

        let cheer = try note("cheer", #"{"actor_name":"Sam","emoji":"fire","user_book_id":"\#(copy)","book_title":"Piranesi","part":"rating"}"#)
        XCTAssertEqual(cheer.text().title, "🔥 Sam cheered your rating of Piranesi")
        XCTAssertNil(cheer.text().body)
        XCTAssertEqual(cheer.destination, review)

        let one = try note("friend_review", #"{"actor_name":"Maya","user_book_id":"\#(copy)","book_title":"Piranesi"}"#)
        XCTAssertEqual(one.text().title, "Maya reviewed Piranesi")
        XCTAssertEqual(one.destination, review)
        let three = try note("friend_review", #"{"actor_name":"Maya","user_book_id":"\#(copy)","book_title":"Babel","count":3}"#)
        XCTAssertEqual(three.text().title, "Maya reviewed 3 books")
        XCTAssertEqual(three.destination, .cheers)

        XCTAssertEqual(AppNotification.destination(forPath: "/reviews/\(copy)"), review)
        XCTAssertEqual(AppNotification.destination(forPath: "/reviews"), .cheers)

        let report = try note("report", #"{"subject_type":"review_reply","reason":"spam"}"#)
        XCTAssertEqual(report.text().title, "New report about a reply to a review")
    }

    func testFriendsReviewsAreOffUntilAskedFor() {
        XCTAssertEqual(NotifyPrefs.defaults["reviews"], NotifyPrefs.Channels(push: false, email: false))
        XCTAssertTrue(NotifyPrefs.categories.contains { $0.key == "reviews" })
        XCTAssertEqual(Set(NotifyPrefs.categories.map(\.key)), Set(NotifyPrefs.defaults.keys))
    }
}
