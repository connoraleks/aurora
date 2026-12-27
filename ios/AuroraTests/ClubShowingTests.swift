import XCTest
@testable import Aurora

/// What a club shares with people who aren't in it. Same cases as src/domain/club-showing.test.ts,
/// which also checks the words match.
final class ClubShowingTests: XCTestCase {
    private let club = UUID(uuidString: "0D9A4F8E-2A59-4D0A-8E0B-6A8F0C6D2B11")!

    private func showing(_ stage: ClubShowing.Stage, _ titles: [String], total: Int? = nil, canShare: Bool = true) -> ClubShowing {
        ClubShowing(stage: stage, roundTitle: stage == .upNext ? nil : "February pick", total: total ?? titles.count,
                    books: titles.map { ClubShowing.ShownBook(book: SpaceBook(id: UUID(), title: $0, authors: ["Noor Haddad"], coverUrl: nil)) },
                    canShare: canShare)
    }

    func testReadsWhatTheDatabaseSends() throws {
        let sent = """
        {"stage":"voting","title":"February pick","total":4,"can_share":true,"books":[
         {"id":"00000000-0000-4000-8000-000000000001","title":"Night Ferry","authors":["Noor Haddad"],"cover_url":null,"page_count":256,"subjects":["mystery"],"comic_kind":null},
         {"nope":1},
         {"id":"00000000-0000-4000-8000-000000000002","title":"Lantern","authors":null,"cover_url":null,"page_count":null,"subjects":null,"comic_kind":"graphic_novel"}]}
        """
        let read = try JSONDecoder().decode(ClubShowing.self, from: Data(sent.utf8))
        XCTAssertEqual(read.stage, .voting)
        XCTAssertEqual(read.roundTitle, "February pick")
        XCTAssertEqual(read.total, 4)
        XCTAssertTrue(read.canShare)
        XCTAssertEqual(read.books.map(\.book.title), ["Night Ferry", "Lantern"])
        XCTAssertEqual(read.books.map(\.facts), ["Mystery · 256 pages", "Graphic novels"])
        XCTAssertThrowsError(try JSONDecoder().decode(ClubShowing.self, from: Data(#"{"stage":"closed","books":[]}"#.utf8)))
    }

    func testTheShareButtonIsWithTheRoundElseOnUpNext() {
        XCTAssertTrue(showing(.voting, ["A"]).shares(on: .vote))
        XCTAssertTrue(showing(.nominating, ["A"]).shares(on: .vote))
        XCTAssertFalse(showing(.voting, ["A"]).shares(on: .upNext))
        XCTAssertTrue(showing(.upNext, ["A"]).shares(on: .upNext))
        XCTAssertFalse(showing(.upNext, ["A"]).shares(on: .vote))
        XCTAssertFalse(showing(.nominating, []).shares(on: .vote))
        XCTAssertFalse(showing(.voting, ["A"], canShare: false).shares(on: .vote))
    }

    func testTheWordsFollowTheClub() {
        XCTAssertEqual(showing(.voting, ["A"]).heading(clubName: "The Night Owls"), "Vote on our next book")
        XCTAssertEqual(showing(.voting, ["A", "B"]).line, "February pick is open now. Join to rank these.")
        XCTAssertEqual(showing(.nominating, ["A", "B"]).line, "2 books so far. Add yours before voting opens.")
        XCTAssertEqual(showing(.nominating, []).line, "Nothing suggested yet. Yours could be the first.")
        XCTAssertEqual(showing(.upNext, []).heading(clubName: "The Night Owls"), "Up next for The Night Owls")
        XCTAssertEqual(showing(.upNext, ["Night Ferry"]).line, "Night Ferry is next.")
        XCTAssertEqual(showing(.upNext, ["Night Ferry", "Salt & Signal"]).line, "Night Ferry is next, then Salt & Signal.")
        XCTAssertNil(showing(.voting, ["A"]).rest)
        XCTAssertEqual(showing(.voting, ["A"], total: 2).rest, "1 more book once you join.")
    }

    func testJoiningLandsOnTheVoteWhileThereIsOne() {
        XCTAssertEqual(ClubShowing.route(club, showing(.voting, ["A"])).withClubBehind, [.club(club), .vote(club)])
        XCTAssertEqual(ClubShowing.route(club, showing(.nominating, [])), .vote(club))
        XCTAssertEqual(ClubShowing.route(club, showing(.upNext, ["A"])).withClubBehind, [.club(club)])
        XCTAssertEqual(ClubShowing.route(club, nil), .club(club))
    }

    func testThePictureGoesOutWithALinkThatLetsPeopleJoin() {
        let request = ShareCard.Request(.clubShowing(clubId: club, clubName: "The Night Owls", stage: .voting, code: "K7MQ2XWPAB"))
        XCTAssertEqual(request.payload, ["kind": "club_showing", "clubId": "0d9a4f8e-2a59-4d0a-8e0b-6a8f0c6d2b11"])
        XCTAssertEqual(request.fileName, "the-night-owls-next-book.png")
        XCTAssertEqual(request.link?.absoluteString, "https://bookworms.live/join/K7MQ2XWPAB")
        XCTAssertEqual(request.plainLink?.url, request.link)
        XCTAssertEqual(request.accessibilityLabel, "The books The Night Owls is choosing from, on a picture to share")
    }

    func testARefusalInWords() {
        XCTAssertEqual(ClubShowing.Share.refusal("PostgrestError: club_share_not_allowed"), ClubShowing.Share.notAllowed)
        XCTAssertEqual(ClubShowing.Share.refusal("offline"), ClubShowing.Share.problem)
    }

    func testAnInviteShowsTheBooksOnlyWhenItWasShared() throws {
        let row = #""club_id":"0d9a4f8e-2a59-4d0a-8e0b-6a8f0c6d2b11","club_name":"Tuesday Readers","member_count":4,"role":"member""#
        XCTAssertNil(try JSONDecoder().decode(AuroraAPI.InvitePreview.self, from: Data(#"{\#(row),"showing":null}"#.utf8)).showing)
        let shared = try JSONDecoder().decode(AuroraAPI.InvitePreview.self, from: Data(#"{\#(row),"showing":{"stage":"nominating","title":"Spring","total":0,"books":[]}}"#.utf8))
        XCTAssertEqual(shared.showing?.stage, .nominating)
    }

    func testNamesTakeTheirApostrophe() {
        XCTAssertEqual(Words.possessive("Ana"), "Ana's")
        XCTAssertEqual(Words.possessive("The Night Owls"), "The Night Owls'")
    }
}
