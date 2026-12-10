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

    func testMarkersStackPeopleWhoAreClose() {
        let a = UUID(), b = UUID(), c = UUID()
        let markers = RaceRow.markers([row(a, 50), row(b, 52), row(c, 10)])
        XCTAssertEqual(markers.map(\.stack), [0, 1, 0])
        XCTAssertEqual(markers.map(\.row.userId), [b, a, c])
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
