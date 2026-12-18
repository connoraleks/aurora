import XCTest
@testable import Aurora

/// The same cases as src/domain/friend-status.test.ts.
final class FriendStatusTests: XCTestCase {
    private let now = Timestamp.date("2026-12-16T20:00:00Z")!

    private func ago(_ minutes: Double) -> String { Timestamp.string(now.addingTimeInterval(-minutes * 60)) }

    private func book(_ title: String) -> BookSummary {
        BookSummary(id: UUID(), title: title, authors: [], coverUrl: nil)
    }

    private func person(_ name: String) -> Person {
        Person(id: UUID(), username: name.lowercased().replacingOccurrences(of: " ", with: "_"), displayName: name, avatarUrl: nil)
    }

    private func link(_ person: Person) -> FriendLink { FriendLink(person: person, friendshipId: UUID()) }

    private func reading(_ person: Person, _ title: String, minutesAgo: Double, logged: Bool = false) -> (user: UUID, book: BookSummary, startedAt: String, loggedAt: String?) {
        (user: person.id, book: book(title), startedAt: ago(minutesAgo), loggedAt: logged ? ago(minutesAgo) : nil)
    }

    private func progress(_ person: Person, _ title: String, percent: Double, minutesAgo: Double) -> (user: UUID, book: BookSummary, percent: Double, at: String) {
        (user: person.id, book: book(title), percent: percent, at: ago(minutesAgo))
    }

    func testShortAgo() {
        XCTAssertEqual(FriendStatus.shortAgo(ago(0), now: now), "now")
        XCTAssertEqual(FriendStatus.shortAgo(ago(12), now: now), "12m")
        XCTAssertEqual(FriendStatus.shortAgo(ago(125), now: now), "2h")
        XCTAssertEqual(FriendStatus.shortAgo(ago(60 * 24 * 3), now: now), "3d")
        XCTAssertEqual(FriendStatus.shortAgo(ago(60 * 24 * 36), now: now), "5w")
        XCTAssertEqual(FriendStatus.shortAgo(ago(60 * 24 * 400), now: now), "1y")
        // A clock a little ahead never shows a negative time.
        XCTAssertEqual(FriendStatus.shortAgo(ago(-5), now: now), "now")
    }

    func testReadingTime() {
        XCTAssertEqual(FriendStatus.readingTime(ago(0), now: now), "just started")
        XCTAssertEqual(FriendStatus.readingTime(ago(18), now: now), "18 min")
        XCTAssertEqual(FriendStatus.readingTime(ago(65), now: now), "1 h 5 min")
    }

    func testLinesAndCaptions() {
        let a = person("Amy"), b = person("Bea"), c = person("Cal"), d = person("Dot")
        let statuses = FriendStatus.statuses(
            reading: [reading(a, "The Lantern Keeper", minutesAgo: 18)],
            activity: [
                progress(a, "Older", percent: 10, minutesAgo: 300),
                progress(b, "Old", percent: 20, minutesAgo: 500),
                progress(b, "The Salt Road", percent: 62.9, minutesAgo: 120),
                progress(c, "The Glass Orchard", percent: 100, minutesAgo: 60 * 26),
            ]
        )
        // Reading now wins over older progress.
        XCTAssertEqual(statuses[a.id]?.line(now: now), "The Lantern Keeper · 18 min")
        XCTAssertEqual(statuses[a.id]?.chipCaption(now: now), "18 min")
        // The newest progress per friend; percents round down, as everywhere.
        XCTAssertEqual(statuses[b.id]?.line(now: now), "62% through The Salt Road · 2h")
        XCTAssertEqual(statuses[b.id]?.chipCaption(now: now), "2h ago")
        XCTAssertEqual(statuses[c.id]?.line(now: now), "Finished The Glass Orchard · 1d")
        XCTAssertNil(statuses[d.id])
        XCTAssertNil(FriendStatus().line(now: now))
        XCTAssertNil(FriendStatus().chipCaption(now: now))
    }

    func testLoggedReadingNow() {
        let a = person("Amy"), b = person("Bea")
        let statuses = FriendStatus.statuses(
            reading: [reading(a, "Carl", minutesAgo: 4, logged: true), reading(b, "Piranesi", minutesAgo: 0, logged: true)],
            activity: []
        )
        XCTAssertEqual(statuses[a.id]?.line(now: now), "Carl · 4m ago")
        XCTAssertEqual(statuses[a.id]?.chipCaption(now: now), "4m ago")
        XCTAssertEqual(statuses[b.id]?.chipCaption(now: now), "just now")
    }

    /// Same cases as "reading now" in src/domain/social.test.ts.
    func testPresenceFreshnessAndCaption() {
        let t = Timestamp.date("2026-12-10T20:00:00Z")!
        XCTAssertTrue(ReadingNow.isFresh(updatedAt: "2026-12-10T19:45:00Z", via: "log", now: t))
        XCTAssertFalse(ReadingNow.isFresh(updatedAt: "2026-12-10T19:44:59Z", via: "log", now: t))
        XCTAssertTrue(ReadingNow.isFresh(updatedAt: "2026-12-10T19:55:00Z", via: "reader", now: t))
        XCTAssertFalse(ReadingNow.isFresh(updatedAt: "2026-12-10T19:50:00Z", via: "reader", now: t))
        XCTAssertEqual(ReadingNow.loggedAgo("2026-12-10T19:59:30Z", now: t), "logged just now")
        XCTAssertEqual(ReadingNow.caption(startedAt: "2026-12-10T19:48:00Z", updatedAt: "2026-12-10T19:56:00Z", via: "log", now: t), "logged 4m ago")
        XCTAssertEqual(ReadingNow.caption(startedAt: "2026-12-10T19:48:00Z", updatedAt: "2026-12-10T19:56:00Z", via: "reader", now: t), "for 12 min")
    }

    func testJustNowCaption() {
        let a = person("Amy")
        let statuses = FriendStatus.statuses(reading: [], activity: [progress(a, "A", percent: 5, minutesAgo: 0)])
        XCTAssertEqual(statuses[a.id]?.chipCaption(now: now), "just now")
    }

    /// Same case as "counts time in the app..." in src/domain/friend-status.test.ts.
    func testLastActive() {
        let sean = person("Sean"), amy = person("Amy"), new = person("New"), zoe = person("Zoe")
        let statuses = FriendStatus.statuses(
            reading: [],
            activity: [progress(sean, "Carl", percent: 40, minutesAgo: 60 * 22), progress(amy, "A", percent: 10, minutesAgo: 30)],
            active: [(user: sean.id, at: ago(25)), (user: amy.id, at: ago(60 * 5)), (user: new.id, at: ago(0))]
        )
        // Sean cheered 25 minutes ago; his last log was 22 hours ago.
        XCTAssertEqual(statuses[sean.id]?.chipCaption(now: now), "25m ago")
        // The line still says when the progress was.
        XCTAssertEqual(statuses[sean.id]?.line(now: now), "40% through Carl · 22h")
        // A newer log wins over an older visit.
        XCTAssertEqual(statuses[amy.id]?.chipCaption(now: now), "30m ago")
        // No progress to show yet.
        XCTAssertEqual(statuses[new.id]?.line(now: now), "Active just now")
        XCTAssertEqual(statuses[new.id]?.chipCaption(now: now), "just now")
        let ordered = FriendStatus.order([amy, new, sean, zoe].map(link), by: statuses)
        XCTAssertEqual(ordered.map(\.person.displayName), ["New", "Sean", "Amy", "Zoe"])
    }

    func testOrder() {
        let zed = person("Zed"), amy = person("Amy"), bea = person("Bea"), cal = person("Cal"), dot = person("Dot")
        let statuses = FriendStatus.statuses(
            reading: [reading(zed, "Z", minutesAgo: 40), reading(cal, "C", minutesAgo: 5)],
            activity: [
                progress(amy, "A", percent: 10, minutesAgo: 600),
                progress(dot, "D", percent: 10, minutesAgo: 60),
                progress(zed, "Z", percent: 10, minutesAgo: 1),
            ]
        )
        let ordered = FriendStatus.order([zed, amy, bea, cal, dot].map(link), by: statuses)
        XCTAssertEqual(ordered.map(\.person.displayName), ["Cal", "Zed", "Dot", "Amy", "Bea"])
    }

    func testMatch() {
        let maya = link(Person(id: UUID(), username: "maya_reads", displayName: "Maya Okafor", avatarUrl: nil))
        let theo = link(Person(id: UUID(), username: "theo", displayName: "Theo Lind", avatarUrl: nil))
        let friends = [maya, theo]
        XCTAssertEqual(FriendStatus.match(friends, query: "may"), [maya])
        XCTAssertEqual(FriendStatus.match(friends, query: "@THEO"), [theo])
        XCTAssertEqual(FriendStatus.match(friends, query: "lind"), [theo])
        XCTAssertEqual(FriendStatus.match(friends, query: "maya reads"), [maya])
        XCTAssertEqual(FriendStatus.match(friends, query: "m"), [])
        XCTAssertEqual(FriendStatus.match(friends, query: "zz"), [])
    }
}
