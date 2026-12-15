import XCTest
@testable import Aurora

/// Cheer rows in Social's Friend activity (mirrors groupCheers() in src/domain/social.ts) and where cheers lead.
final class CheerHistoryTests: XCTestCase {
    private let gavin = UUID()
    private let ana = UUID()

    private func cheer(_ emoji: String, from: UUID?, name: String = "Gavin Hart", at: String, event: Int? = nil, achievement: Int? = nil) throws -> CheerReceived {
        let fromJSON = from.map { #"{"id":"\#($0.uuidString)","username":"u\#($0.uuidString.prefix(4))","display_name":"\#(name)","avatar_url":null}"# } ?? "null"
        let eventJSON = event.map { #"{"id":\#($0),"percent":40,"book":{"id":"\#(UUID().uuidString)","title":"Dune","authors":["Frank Herbert"],"cover_url":null}}"# } ?? "null"
        let achievementJSON = achievement.map { #"{"id":\#($0),"key":"doorstopper","level":1}"# } ?? "null"
        let json = """
        {"id":"\(UUID().uuidString)","emoji":"\(emoji)","created_at":"\(at)","from":\(fromJSON),"event":\(eventJSON),"achievement":\(achievementJSON)}
        """
        return try JSONDecoder().decode(CheerReceived.self, from: Data(json.utf8))
    }

    func testGroupsByWhatWasCheeredNewestFirst() throws {
        let groups = CheerHistory.group([
            try cheer("clap", from: gavin, at: "2026-12-10T10:00:00Z", event: 1),
            try cheer("party", from: ana, name: "Ana Ruiz", at: "2026-12-12T10:00:00Z", event: 1),
            try cheer("fire", from: gavin, at: "2026-12-11T10:00:00Z", event: 1),
            try cheer("party", from: gavin, at: "2026-12-13T10:00:00Z", achievement: 7),
        ])
        XCTAssertEqual(groups.map(\.id), ["a:7", "e:1"])
        XCTAssertEqual(groups[1].people.map(CheerHistory.firstName), ["Ana", "Gavin"])
        XCTAssertEqual(groups[1].cheers, [.clap, .fire, .party])
        XCTAssertEqual(groups[1].latest.createdAt, "2026-12-12T10:00:00Z")
    }

    func testSkipsHiddenPeopleAndUnknownKinds() throws {
        XCTAssertTrue(CheerHistory.group([
            try cheer("party", from: nil, at: "2026-12-10T10:00:00Z", event: 1),
            try cheer("heart", from: gavin, at: "2026-12-10T10:00:00Z", event: 2),
        ]).isEmpty)
    }

    func testNames() {
        XCTAssertEqual(CheerHistory.names(["Gavin"]), "Gavin")
        XCTAssertEqual(CheerHistory.names(["Gavin", "Ana"]), "Gavin and Ana")
        XCTAssertEqual(CheerHistory.names(["Gavin", "Ana", "Leo"]), "Gavin, Ana and Leo")
        XCTAssertEqual(CheerHistory.names(["Gavin", "Ana", "Leo", "Mo"]), "Gavin, Ana and 2 others")
    }

    func testCheerNotificationsOpenSocialCheers() throws {
        let json = """
        {"id":"\(UUID().uuidString)","kind":"cheer","club_id":null,
         "data":{"actor_name":"Gavin","username":"gavin","emoji":"clap","book_id":"\(UUID().uuidString)","book_title":"Dune"},
         "created_at":"2026-12-13T00:00:00Z","updated_at":"2026-12-13T00:00:00Z","read_at":null}
        """
        let n = try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
        XCTAssertEqual(n.destination, .cheers)
        // A push carries the website's path.
        XCTAssertEqual(AppNotification.destination(forPath: "/friends#activity"), .cheers)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends"), .friends)
        XCTAssertEqual(AppNotification.destination(forPath: "/friends/league#top"), .league)
    }
}
