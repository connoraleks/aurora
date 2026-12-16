import XCTest
@testable import Aurora

/// Home's New for you card leaves out cheers while the cheers line under the greeting shows
/// them (mirrors newForYouRows() in src/domain/notifications.ts).
final class NewForYouTests: XCTestCase {
    private func note(_ kind: String) throws -> AppNotification {
        let json = """
        {"id":"\(UUID().uuidString)","kind":"\(kind)","club_id":null,"data":{},"created_at":"2026-12-15T10:00:00Z","updated_at":"2026-12-15T10:00:00Z","read_at":null}
        """
        return try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
    }

    func testSkipsCheersOnlyWhileTheCheersLineShows() throws {
        let unread = [try note("cheer"), try note("reply"), try note("cheer"), try note("friend_request")]
        XCTAssertEqual(NewForYou.items(unread, skipsCheers: true).map(\.kind), ["reply", "friend_request"])
        XCTAssertEqual(NewForYou.items(unread, skipsCheers: false).count, 4)
    }
}
