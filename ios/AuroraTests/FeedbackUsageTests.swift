import XCTest
@testable import Aurora

/// In-app feedback notifications and the usage-stats hash (must match src/lib/usage-stats.ts).
final class FeedbackUsageTests: XCTestCase {
    private func notification(kind: String, data: String) throws -> AppNotification {
        let json = """
        {"id":"\(UUID().uuidString)","kind":"\(kind)","club_id":null,"data":\(data),
         "created_at":"2026-12-14T00:00:00Z","updated_at":"2026-12-14T00:00:00Z","read_at":null}
        """
        return try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
    }

    func testFeedbackNotificationReadsLikeTheWebsite() throws {
        let one = try notification(kind: "feedback", data: #"{"count":1,"platform":"ios","snippet":"Love it"}"#)
        XCTAssertEqual(one.text().title, "New feedback from the iPhone app")
        XCTAssertEqual(one.text().body, "\u{201C}Love it\u{201D}")
        XCTAssertEqual(one.destination, .web("reports"))
        let many = try notification(kind: "feedback", data: #"{"count":4,"platform":"web"}"#)
        XCTAssertEqual(many.text().title, "4 new feedback notes")
    }

    func testUsageHashMatchesTheWebsite() {
        // node -e 'console.log(require("crypto").createHash("sha256").update("bookworms-usage-v1:6f1c2a3e-1111-4a2b-9c3d-123456789abc").digest("hex"))'
        let id = UUID(uuidString: "6F1C2A3E-1111-4A2B-9C3D-123456789ABC")!
        XCTAssertEqual(UsageStats.hash(id), "889326ef650b45c84d253a9278aad577bd28ed8ec8a33523aedf631ce39a7837")
    }
}
