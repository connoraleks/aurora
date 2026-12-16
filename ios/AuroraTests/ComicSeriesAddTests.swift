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
