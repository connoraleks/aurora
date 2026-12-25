import XCTest
@testable import Aurora

/// "What's new" shows each date once, with that day's updates under it.
final class WhatsNewDaysTests: XCTestCase {
    private func release(_ id: String, _ day: String, _ titles: [String]) -> WhatsNewRelease {
        let liveAt = try! Date.ISO8601FormatStyle().parse("\(day)T17:00:00Z")
        let items = titles.map { WhatsNewItem(title: $0, how: "", icon: "star", action: nil) }
        return WhatsNewRelease(id: id, liveAt: liveAt, items: items)
    }

    func testUpdatesOnTheSameDayShareOneDate() {
        let days = WhatsNewRelease.byDay([
            release("c", "2026-12-14", ["Quotes"]),
            release("b", "2026-12-14", ["Bookcase"]),
            release("a", "2026-12-12", ["Library"]),
        ])
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].items.map(\.title), ["Quotes", "Bookcase"])
        XCTAssertEqual(days[0].id, "c")
        XCTAssertEqual(days[1].items.map(\.title), ["Library"])
    }

    func testDifferentDaysStayApart() {
        let days = WhatsNewRelease.byDay([release("b", "2026-12-15", ["One"]), release("a", "2026-12-13", ["Two"])])
        XCTAssertEqual(days.map(\.id), ["b", "a"])
        XCTAssertEqual(WhatsNewRelease.byDay([]).count, 0)
    }

    // The same cases as src/domain/whats-new.test.ts.
    private func at(_ iso: String) -> Date { try! Date.ISO8601FormatStyle().parse(iso) }

    private func ids(_ releases: [WhatsNewRelease], seen: String? = nil, joined: String? = nil, built: String = "2027-06-01T00:00:00Z", now: String = "2026-12-21T00:00:00Z") -> [String] {
        WhatsNew.releasesToShow(releases, seenId: seen, joinedAt: joined.map(at), builtAt: at(built), now: at(now)).map(\.id)
    }

    func testEveryReleaseSinceTheLastOneSeenShows() {
        let releases = [release("2026-12-20", "2026-12-20", ["B"]), release("2026-12-12", "2026-12-12", ["A"])]
        XCTAssertEqual(ids(releases, joined: "2026-12-01T00:00:00Z"), ["2026-12-20", "2026-12-12"])
        XCTAssertEqual(ids(releases, seen: "2026-12-12"), ["2026-12-20"])
        XCTAssertEqual(ids(releases, seen: "2026-12-20"), [])
        XCTAssertEqual(ids(releases.reversed()), ["2026-12-20", "2026-12-12"])
    }

    func testAnUpdateThatSkipsSeveralTellsAboutAllOfThem() {
        let releases = [
            release("2026-12-24h", "2026-12-24", ["Pick"]),
            release("2026-12-24g", "2026-12-23", ["Finish by"]),
            release("2026-12-22", "2026-12-22", ["Themes"]),
            release("2026-12-16", "2026-12-16", ["Old"]),
        ]
        let shown = WhatsNew.releasesToShow(releases, seenId: "2026-12-16", joinedAt: nil, builtAt: at("2026-12-25T00:00:00Z"), now: at("2026-12-26T00:00:00Z"))
        XCTAssertEqual(shown.map(\.id), ["2026-12-24h", "2026-12-24g", "2026-12-22"])
        let update = WhatsNewUpdate(shown)
        XCTAssertEqual(update?.id, "2026-12-24h")
        XCTAssertEqual(update?.items.map(\.title), ["Pick", "Finish by", "Themes"])
        XCTAssertNil(WhatsNewUpdate([]))
    }

    func testOnlyWhatThisBuildHasAndWhatCameAfterJoining() {
        let releases = [release("2026-12-20", "2026-12-20", ["B"]), release("2026-12-12", "2026-12-12", ["A"])]
        XCTAssertEqual(ids(releases, built: "2026-12-15T00:00:00Z"), ["2026-12-12"])
        XCTAssertEqual(ids(releases, seen: "2026-12-12", built: "2026-12-15T00:00:00Z"), [])
        XCTAssertEqual(ids(releases, joined: "2026-12-20T18:00:00Z"), [])
        XCTAssertEqual(ids(releases, joined: "2026-12-15T00:00:00Z"), ["2026-12-20"])
        XCTAssertEqual(ids(releases, now: "2027-03-01T00:00:00Z"), [])
        XCTAssertEqual(ids(releases, now: "2027-01-30T00:00:00Z"), ["2026-12-20"])
    }

    func testTheSheetListsSixAndOneOrTwoMoreRatherThanAButtonForThem() {
        XCTAssertEqual([1, 6, 7, 8, 9, 33].map(WhatsNew.popupFirst), [1, 6, 7, 8, 6, 6])
    }

    private func highlights(_ count: Int, headlines: Set<Int>) -> [WhatsNewItem] {
        (0 ..< count).map { WhatsNewItem(title: "\($0)", how: "", icon: "star", action: nil, headline: headlines.contains($0) ? true : nil) }
    }

    func testTheHeadlinesLeadOnlyWhenTheRestWaitBehindAButton() {
        XCTAssertEqual(WhatsNew.popupOrder(highlights(8, headlines: [5])).map(\.title), (0 ..< 8).map(String.init))
        XCTAssertEqual(WhatsNew.popupOrder(highlights(9, headlines: [4, 7])).map(\.title), ["4", "7", "0", "1", "2", "3", "5", "6", "8"])
    }

    func testAnOpenSettingsButtonHasSomewhereToGo() {
        let action = WhatsNewItem.Action(label: "Open Settings", to: "settings")
        XCTAssertEqual(WhatsNewItem(title: "T", how: "", icon: "star", action: action).route, .settings)
    }

    func testALeadHasTheSheetToItself() {
        let action = WhatsNewItem.Action(label: "Make it yours", to: "make-it-yours")
        let lead = WhatsNewItem(title: "The personalization update", how: "", icon: "star", action: action, lead: true)
        let told = WhatsNew.popupLead([highlights(1, headlines: [])[0], lead])
        XCTAssertEqual(told.lead, lead)
        XCTAssertEqual(told.rest.map(\.title), ["0"])
        XCTAssertEqual(lead.route, .makeItYours)
        XCTAssertNil(WhatsNew.popupLead(highlights(3, headlines: [1])).lead)
        XCTAssertEqual(WhatsNew.popupLead(highlights(3, headlines: [1])).rest.count, 3)
    }

    func testAHeadlineIsOptionalInTheList() throws {
        let json = #"[{"title":"A","how":"","icon":"star","headline":true},{"title":"B","how":"","icon":"star"}]"#
        let items = try JSONDecoder().decode([WhatsNewItem].self, from: Data(json.utf8))
        XCTAssertEqual(items.map(\.headline), [true, nil])
    }
}
