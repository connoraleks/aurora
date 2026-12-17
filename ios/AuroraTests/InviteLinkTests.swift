import XCTest
@testable import Aurora

/// Club invites that reach the app by link, by paste, or typed (PendingInvite.swift, DeepLinks).
final class InviteLinkTests: XCTestCase {
    func testOpenedLinkRoutesToJoin() {
        XCTAssertEqual(DeepLinks.route(for: URL(string: "https://bookworms.live/join/n7j9z-83nqa")!), .join("N7J9Z83NQA"))
    }

    func testPastedTextFindsTheInvite() {
        XCTAssertEqual(PendingInviteLink.code(in: "https://bookworms.live/join/N7J9Z83NQA"), "N7J9Z83NQA")
        XCTAssertEqual(PendingInviteLink.code(in: "Join my club! https://www.bookworms.live/join/N7J9Z83NQA see you there"), "N7J9Z83NQA")
        XCTAssertEqual(PendingInviteLink.code(in: "bookworms.live/join/N7J9Z-83NQA"), "N7J9Z83NQA")
        XCTAssertEqual(PendingInviteLink.code(in: "<https://bookworms.live/join/N7J9Z83NQA>"), "N7J9Z83NQA")
    }

    func testOtherLinksAreNotInvites() {
        XCTAssertNil(PendingInviteLink.code(in: "https://example.com/join/N7J9Z83NQA"))
        XCTAssertNil(PendingInviteLink.code(in: "https://bookworms.live/books/6f1c2d3e-4a5b-4c6d-8e7f-0123456789ab"))
        XCTAssertNil(PendingInviteLink.code(in: "https://bookworms.live/join/SHORT"))
        XCTAssertNil(PendingInviteLink.code(in: "just some words"))
    }

    func testTypedCodesStillWork() {
        XCTAssertEqual(InviteCode.extract(from: "n7j9z-83nqa"), "N7J9Z83NQA")
        XCTAssertEqual(InviteCode.extract(from: "https://bookworms.live/join/N7J9Z83NQA"), "N7J9Z83NQA")
    }
}
