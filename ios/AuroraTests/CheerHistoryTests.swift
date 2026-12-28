import XCTest
@testable import Aurora

/// Cheer rows in Social's Friend activity (mirrors groupCheers() in src/domain/social.ts) and where cheers lead.
final class CheerHistoryTests: XCTestCase {
    private let gavin = UUID()
    private let ana = UUID()

    private func cheer(_ emoji: String, from: UUID?, name: String = "Gavin Hart", at: String, event: Int? = nil, percent: Double = 40, achievement: Int? = nil) throws -> CheerReceived {
        let fromJSON = from.map { #"{"id":"\#($0.uuidString)","username":"u\#($0.uuidString.prefix(4))","display_name":"\#(name)","avatar_url":null}"# } ?? "null"
        let eventJSON = event.map { #"{"id":\#($0),"percent":\#(percent),"book":{"id":"\#(UUID().uuidString)","title":"Dune","authors":["Frank Herbert"],"cover_url":null}}"# } ?? "null"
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

    func testCheersOnAReviewGroupByTheCopy() throws {
        let copy = "00000000-0000-4000-8000-0000000000C1"
        func onCopy(_ emoji: String, from: UUID, at: String) throws -> CheerReceived {
            let json = """
            {"id":"\(UUID().uuidString)","emoji":"\(emoji)","created_at":"\(at)","from":{"id":"\(from.uuidString)","username":"u","display_name":"Gavin Hart","avatar_url":null},"event":null,"achievement":null,"copy":{"id":"\(copy)","rating":9,"review":"Loved it","book":{"id":"\(UUID().uuidString)","title":"Dune","authors":["Frank Herbert"],"cover_url":null}}}
            """
            return try JSONDecoder().decode(CheerReceived.self, from: Data(json.utf8))
        }
        let groups = CheerHistory.group([
            try onCopy("clap", from: gavin, at: "2026-12-10T10:00:00Z"),
            try onCopy("fire", from: ana, at: "2026-12-11T10:00:00Z"),
        ])
        // Lowercase, as the website writes a copy's id.
        XCTAssertEqual(groups.map(\.id), ["r:\(copy.lowercased())"])
        XCTAssertEqual(groups.first?.cheers, [.clap, .fire])
        XCTAssertEqual(groups.first?.latest.copy?.book?.title, "Dune")
        XCTAssertNil(groups.first.flatMap(CheerHistory.place))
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

    func testPlaceSaysWhereYouWere() throws {
        let progress = CheerHistory.group([try cheer("fire", from: gavin, at: "2026-12-18T16:23:48.149537+00:00", event: 110, percent: 75.14)])
        XCTAssertEqual(CheerHistory.place(progress[0]), "at 75%")
        // A finish already says so in the line; a stamp has no place in a book.
        let finish = CheerHistory.group([try cheer("party", from: gavin, at: "2026-12-18T10:00:00Z", event: 3, percent: 100)])
        XCTAssertNil(CheerHistory.place(finish[0]))
        let stamp = CheerHistory.group([try cheer("party", from: gavin, at: "2026-12-18T10:00:00Z", achievement: 7)])
        XCTAssertNil(CheerHistory.place(stamp[0]))
    }

    func testCheerNotificationFocusesTheNewestCheerRow() {
        // The timeline is newest first: the first cheer row is the cheer that just came in.
        let feed = ["p12", "ce:110", "q9", "ce:105", "a4"]
        XCTAssertEqual(CheerHistory.focus(in: feed, shown: 8), .init(id: "ce:110", needsMore: false))
        // Past the rows shown before "Show more": open the timeline first.
        XCTAssertEqual(CheerHistory.focus(in: feed, shown: 1), .init(id: "ce:110", needsMore: true))
        // No cheers: the card itself.
        XCTAssertNil(CheerHistory.focus(in: ["p1", "a2"], shown: 8))
    }
}
