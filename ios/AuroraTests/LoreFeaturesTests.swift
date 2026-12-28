import XCTest
@testable import Aurora

/// Club race, cheers and Story So Far helpers (mirrors of src/domain/race.ts and social.ts).
final class LoreFeaturesTests: XCTestCase {
    private func row(_ id: UUID, _ percent: Double, weekAgo: Double = 0, finished: Bool = false) -> RaceRow {
        let json = """
        {"user_id":"\(id.uuidString)","progress_percent":\(percent),"status":"\(finished ? "finished" : "reading")","week_ago_percent":\(weekAgo)}
        """
        return try! JSONDecoder().decode(RaceRow.self, from: Data(json.utf8))
    }

    func testPassedYouNamesPeopleWhoOvertookYouThisWeek() {
        let me = UUID(), sam = UUID(), kit = UUID()
        let rows = [row(me, 40, weekAgo: 20), row(sam, 55, weekAgo: 30), row(kit, 70, weekAgo: 60)]
        XCTAssertEqual(RaceRow.passedYou(rows, me: me), [sam])
        XCTAssertEqual(RaceRow.passedYou([row(me, 0), row(sam, 30)], me: me), [])
    }

    /// The same numbers as src/domain/race.test.ts.
    func testRaceLineStandsPeopleSideBySide() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID(), me = UUID()
        let spots = RaceRow.spots([row(a, 50), row(b, 52), row(c, 47), row(d, 10), row(e, 100, finished: true), row(me, 100, finished: true)], me: me)
        XCTAssertEqual(spots.map(\.id), [me, e, b, a, c, d])
        XCTAssertEqual(RaceRow.places(spots, width: 300, gap: 34), [300, 266, 156, 122, 88, 30])
    }

    func testRaceLineLinesPeopleUpForwardAtTheStart() {
        let spots = RaceRow.spots([row(UUID(), 0), row(UUID(), 0), row(UUID(), 5)], me: nil)
        XCTAssertEqual(RaceRow.places(spots, width: 300, gap: 34), [68, 34, 0])
    }

    func testRaceLineShowsThreeOfACrowdAndCountsTheRest() {
        let ids = (0..<6).map { _ in UUID() }
        let me = ids[4], late = UUID()
        let spots = RaceRow.spots(ids.map { row($0, 100, finished: true) } + [row(late, 20)], me: me)
        XCTAssertEqual(spots.map(\.userIds), [[me], [ids[0]], [ids[1]], [ids[2], ids[3], ids[5]], [late]])
        XCTAssertEqual(RaceRow.spots(ids.prefix(4).map { row($0, 100, finished: true) }, me: nil).count, 4)
    }

    func testCheerTally() {
        let me = UUID(), other = UUID()
        let counts = CheerCount.tally([CheerRow(emoji: "party", fromUser: me), CheerRow(emoji: "party", fromUser: other)], viewer: me)
        XCTAssertEqual(counts.map(\.count), [0, 0, 2])
        XCTAssertEqual(counts.map(\.mine), [false, false, true])
    }

    func testRecapChunksSplitAtSentenceEndsAndKeepEverything() {
        let sentence = "The house had many halls and the tide came in twice a day. "
        let text = String(repeating: sentence, count: 300)
        let chunks = RecapText.chunks(text, size: 1_000)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 1_000 })
        XCTAssertTrue(chunks.dropLast().allSatisfy { $0.hasSuffix(".") })
        let words = { (s: String) in s.split(separator: " ").count }
        XCTAssertEqual(chunks.map(words).reduce(0, +), words(text))
    }

    func testRecapChunksHandleTextWithoutBreaks() {
        let text = String(repeating: "x", count: 2_500)
        XCTAssertEqual(RecapText.chunks(text, size: 1_000).map(\.count), [1_000, 1_000, 500])
    }
}
