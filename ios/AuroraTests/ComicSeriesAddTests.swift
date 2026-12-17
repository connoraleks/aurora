@testable import Aurora
import XCTest

/// Adding a whole comic series in one step: the sentences match the website's
/// seriesAddedMessage (src/domain/comics.ts), and the status words match its API.
final class ComicSeriesAddTests: XCTestCase {
    func testMessagesMatchTheWebsite() {
        XCTAssertEqual(SeriesAddStatus.finished.message(added: 5, kind: .issue), "Marked 5 issues read.")
        XCTAssertEqual(SeriesAddStatus.wantToRead.message(added: 1, kind: .collected), "Added 1 volume to Want to read.")
        XCTAssertEqual(SeriesAddStatus.finished.message(added: 0, kind: .issue), "You'd already read all of these.")
        XCTAssertEqual(SeriesAddStatus.wantToRead.message(added: 0, kind: .issue), "These are all in your library already.")
    }

    func testStatusWordsMatchTheAPI() {
        XCTAssertEqual(SeriesAddStatus.finished.rawValue, "finished")
        XCTAssertEqual(SeriesAddStatus.wantToRead.rawValue, "want_to_read")
    }
}

/// Trades linked to the single issues they collect: the sentences match the website
/// (collectsReadLine and tradeNote in src/domain/comics.ts and comic-search.tsx).
final class ComicCollectsTests: XCTestCase {
    func testReadLine() {
        XCTAssertNil(CollectsProgress(label: "World War Hulk #1–5", total: 5, read: 0).readLine)
        XCTAssertEqual(CollectsProgress(label: "x", total: 5, read: 5).readLine, "You've read all 5 of these as single issues.")
        XCTAssertEqual(CollectsProgress(label: "x", total: 5, read: 3).readLine, "You've read 3 of these 5 as single issues.")
    }

    func testAddedNotice() {
        XCTAssertNil(CollectsProgress(label: "x", total: 5, read: 0).addedNotice)
        XCTAssertEqual(CollectsProgress(label: "x", total: 5, read: 5).addedNotice, "Added. You'd already read all 5 issues it collects.")
    }

    func testGrandComicsDatabaseCredit() throws {
        // From the website's add API (no gcdId) and from a Books-tab trade linked through the GCD.
        let metron = try JSONDecoder().decode(CollectsProgress.self, from: Data(#"{"label":"Saga #1–6","total":6,"read":2}"#.utf8))
        XCTAssertNil(metron.gcdURL)
        let gcd = CollectsProgress(label: "World War Hulk #1–5", total: 0, read: 0, gcdId: "355012")
        XCTAssertEqual(gcd.gcdURL?.absoluteString, "https://www.comics.org/issue/355012/")
        XCTAssertNil(gcd.readLine)
        XCTAssertNil(CollectsProgress(label: "x", total: 0, read: 0, gcdId: "12a").gcdURL)
    }

    func testTradeNote() throws {
        let json = #"[{"metronId":"1","metronSeriesId":"9","seriesName":"World War Hulk (2007)","number":"1","position":1,"title":"World War Hulk #1","coverUrl":null,"publishedYear":2007,"storeDate":null,"kind":"issue","pageCount":null,"authors":[],"isbn13":null},{"metronId":"2","metronSeriesId":"9","seriesName":"World War Hulk (2007)","number":"2","position":2,"title":"World War Hulk #2","coverUrl":null,"publishedYear":2007,"storeDate":null,"kind":"issue","pageCount":null,"authors":[],"isbn13":null}]"#
        let issues = try JSONDecoder().decode([ComicIssue].self, from: Data(json.utf8))
        XCTAssertNil(ComicTrades.note(issues: issues, inTrades: [:]))
        XCTAssertEqual(ComicTrades.note(issues: issues, inTrades: ["1": "World War Hulk HC", "2": "World War Hulk HC"]), "Your World War Hulk HC already has 2 of these.")
        XCTAssertEqual(ComicTrades.note(issues: issues, inTrades: ["1": "A", "2": "B"]), "Trades in your library already have 2 of these.")
    }
}
