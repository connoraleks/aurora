import XCTest
@testable import Aurora

/// "Help me pick". Same cases as src/domain/pick-vote.test.ts, which also checks the words match.
final class PickVoteTests: XCTestCase {
    private func book(_ n: Int, _ votes: Int?) -> PickVote.Book {
        let id = UUID(uuidString: "00000000-0000-4000-8000-00000000000\(n)")!
        return PickVote.Book(book: SpaceBook(id: id, title: "Book \(n)", authors: ["A. Writer"], coverUrl: nil), votes: votes)
    }

    private func vote(_ votes: [Int], closed: Bool = false) -> PickVote {
        PickVote(code: "k7mq2xwp", name: "Sam", closesAt: "2026-12-27T10:00:00Z", closed: closed, total: votes.reduce(0, +),
                 books: votes.enumerated().map { book($0.offset + 1, $0.element) })
    }

    func testReadsWhatTheDatabaseSends() throws {
        let sent = """
        {"code":"k7mq2xwp","name":"Sam","closes_at":"2026-12-27T10:00:00.123456+00:00","closed":false,"mine":true,"voted_for":null,"total":3,
         "books":[{"id":"00000000-0000-4000-8000-000000000001","title":"Piranesi","authors":["Susanna Clarke"],"cover_url":"https://example.com/a.jpg","votes":3},
                  {"id":"00000000-0000-4000-8000-000000000002","title":"Circe","authors":null,"cover_url":null,"votes":0}]}
        """
        let vote = try JSONDecoder().decode(PickVote.self, from: Data(sent.utf8))
        XCTAssertEqual(vote.books.map(\.book.title), ["Piranesi", "Circe"])
        XCTAssertEqual(vote.books.map(\.votes), [3, 0])
        XCTAssertEqual(vote.books.first?.book.coverUrl, "https://example.com/a.jpg")
        XCTAssertEqual(vote.link.absoluteString, "https://bookworms.live/pick/k7mq2xwp")
        XCTAssertEqual(vote.address, "bookworms.live/pick/k7mq2xwp")
        // Never asked: the database answers null.
        XCTAssertNil(try JSONDecoder().decode(PickVote?.self, from: Data("null".utf8)))
    }

    func testTheTimeLeftToTheNearestDayOrHour() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func left(_ hours: Double) -> String { PickVote.timeLeft(until: now.addingTimeInterval(hours * 3600), now: now) }
        XCTAssertEqual(left(71.9), "Closes in 3 days")
        XCTAssertEqual(left(24), "Closes in 1 day")
        XCTAssertEqual(left(23), "Closes in 23 hours")
        XCTAssertEqual(left(1), "Closes in 1 hour")
        XCTAssertEqual(left(0.5), "Closes in less than an hour")
        XCTAssertEqual(left(0), "Voting has closed")
    }

    func testHowItStandsAndHowItWent() {
        XCTAssertEqual(vote([0, 0]).result, "No votes yet")
        XCTAssertEqual(vote([0, 0], closed: true).result, "Nobody voted this time")
        XCTAssertEqual(vote([1, 3]).result, "Book 2 is ahead")
        XCTAssertEqual(vote([2, 2]).result, "It's a tie so far")
        XCTAssertEqual(vote([1, 3], closed: true).result, "The pick: Book 2")
        XCTAssertEqual(vote([2, 2, 1], closed: true).result, "A tie: Book 1 and Book 2")
        XCTAssertEqual([0, 1, 2, 1200].map(PickVote.votesLabel), ["No votes", "1 vote", "2 votes", "1,200 votes"])
    }

    func testThePictureNeedsTwoBooksAndVotesOnceItsOver() {
        XCTAssertTrue(vote([0, 0]).hasPicture)
        XCTAssertFalse(vote([0, 0], closed: true).hasPicture)
        XCTAssertTrue(vote([1, 0], closed: true).hasPicture)
        XCTAssertFalse(vote([0]).hasPicture)
        let asked = ShareCard.Request(.pickVote(code: "k7mq2xwp"))
        XCTAssertEqual(asked.payload, ["kind": "pick_vote"])
        XCTAssertEqual(asked.fileName, "help-me-pick.png")
        XCTAssertEqual(asked.link?.absoluteString, "https://bookworms.live/pick/k7mq2xwp")
        XCTAssertFalse(asked.isCutOut)
    }

    func testARefusalInWords() {
        XCTAssertEqual(PickVote.problem("pick_vote_already_open"), "You already have a vote open. End it before you start another.")
        XCTAssertNil(PickVote.problem("permission denied"))
    }

    func testWhatCanBePutUp() {
        func entry(_ n: Int, _ status: String, own: String? = nil) -> ShelfEntry {
            let id = UUID(uuidString: "00000000-0000-4000-8000-00000000010\(n)")!
            return ShelfEntry(
                id: id, bookId: id, status: status, format: nil, progressPercent: 0, totalPages: nil, totalSeconds: nil, rating: nil,
                review: nil, reviewHasSpoilers: false, moods: [], pace: nil, finishedOn: nil, startedOn: nil, spoilerShield: false,
                updatedAt: "2026-12-24T10:00:00Z",
                book: ShelfEntry.Book(id: id, title: "Book \(n)", authors: [], coverUrl: "standard", isbn13: nil), ownCoverUrl: own
            )
        }
        let library = [entry(1, "reading"), entry(2, "want_to_read"), entry(3, "want_to_read", own: "mine"), entry(4, "finished")]
        let books = PickVote.pickable(library, privateCopies: [library[1].id])
        // The ones you want to read first, your own cover art, and never a private copy.
        XCTAssertEqual(books.map(\.title), ["Book 3", "Book 1", "Book 4"])
        XCTAssertEqual(books.map(\.coverUrl), ["mine", "standard", "standard"])
    }
}
