import XCTest
@testable import Aurora

/// Club superlatives: the same cases as src/domain/club-superlatives.test.ts.
final class ClubSuperlativesTests: XCTestCase {
    private let a = UUID(uuidString: "00000000-0000-0000-0000-00000000000a")!
    private let b = UUID(uuidString: "00000000-0000-0000-0000-00000000000b")!
    private let c = UUID(uuidString: "00000000-0000-0000-0000-00000000000c")!

    private func decode(_ json: String) throws -> ClubSuperlatives {
        try JSONDecoder().decode(ClubSuperlatives.self, from: Data(json.utf8))
    }

    private func title(_ key: ClubSuperlatives.Key, _ amount: Int, _ holders: [UUID]? = nil) -> ClubSuperlatives.Title {
        ClubSuperlatives.Title(key: key, amount: amount, holders: holders ?? [a])
    }

    func testReadsWhatTheDatabaseAnswers() throws {
        let state = try decode("""
        {"enabled":true,"can_edit":true,"members":4,"since":"2026-09-18","titles":[
          {"key":"tastemaker","amount":1,"holders":["\(c.uuidString)"]},
          {"key":"talker","amount":12,"holders":["\(a.uuidString)","\(b.uuidString)"]}]}
        """)
        XCTAssertEqual(state, ClubSuperlatives(enabled: true, canEdit: true, members: 4, titles: [title(.talker, 12, [a, b]), title(.tastemaker, 1, [c])]))
    }

    func testLeavesOutWhatItDoesntKnowAndNeverFails() throws {
        XCTAssertEqual(try decode("{}"), .none)
        let state = try decode("""
        {"enabled":true,"members":"x","titles":[
          {"key":"slowest","amount":3,"holders":["\(a.uuidString)"]},
          {"key":"talker","amount":0,"holders":["\(a.uuidString)"]},
          {"key":"regular","amount":2,"holders":[]},
          {"key":"finisher","amount":2,"holders":["\(a.uuidString)","\(b.uuidString)","\(c.uuidString)"]},
          {"key":"finisher","amount":9,"holders":["\(c.uuidString)"]}]}
        """)
        XCTAssertEqual(state.members, 0)
        XCTAssertFalse(state.canEdit)
        XCTAssertEqual(state.titles, [title(.finisher, 2, [a, b])])
    }

    func testSaysWhySomeoneHoldsATitle() {
        XCTAssertEqual(title(.talker, 12).reason, "12 comments")
        XCTAssertEqual(title(.talker, 12, [a, b]).reason, "12 comments each")
        XCTAssertEqual(title(.regular, 3).reason, "Going to 3 meetings")
        XCTAssertEqual(title(.finisher, 2).reason, "Finished 2 club books")
        XCTAssertEqual(title(.pageTurner, 1240).reason, "Read 1,240 pages")
        XCTAssertEqual(title(.tastemaker, 1).reason, "1 pick the club voted in")
        XCTAssertEqual(title(.tastemaker, 2, [a, b]).reason, "2 picks the club voted in each")
    }

    func testNamesOneHolderOrTwo() {
        XCTAssertEqual(ClubSuperlatives.names(["Ana"]), "Ana")
        XCTAssertEqual(ClubSuperlatives.names(["Ana", "Ben"]), "Ana and Ben")
        XCTAssertEqual(ClubSuperlatives.names([]), "")
    }

    func testSaysSomethingKindWhenThereAreNoTitles() {
        XCTAssertEqual(ClubSuperlatives(enabled: true, canEdit: false, members: 2, titles: []).note, "Titles start once the club has 3 members.")
        XCTAssertEqual(ClubSuperlatives(enabled: true, canEdit: false, members: 5, titles: []).note, "No titles yet. They show up as the club talks, meets and reads.")
        XCTAssertNil(ClubSuperlatives(enabled: true, canEdit: false, members: 5, titles: [title(.talker, 4)]).note)
    }

    func testTheTitlesAndTheirOrderMatchTheWebsite() {
        XCTAssertEqual(ClubSuperlatives.Key.allCases.map(\.rawValue), ["talker", "regular", "finisher", "page_turner", "tastemaker"])
        XCTAssertEqual(ClubSuperlatives.Key.allCases.map(\.title), ["Conversation starter", "Meeting regular", "Sees books through", "Page turner", "Tastemaker"])
        XCTAssertEqual(ClubSuperlatives.days, 90)
        XCTAssertEqual(ClubSuperlatives.membersNeeded, 3)
    }
}
