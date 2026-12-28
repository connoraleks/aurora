import Supabase
import XCTest
@testable import Aurora

/// Loading your library: it finishes whoever asked for it, and two askers share one load.
@MainActor
final class ShelfLoadTests: XCTestCase {
    /// A book opened from a notification covers Home, whose `.task` ends with it. The load used
    /// to end too, and nothing asked again, so your own book had the "Want to read" buttons.
    func testTheLibraryStillLoadsWhenTheScreenThatAskedIsCovered() async throws {
        let shelf = try await sampleShelf()
        let screen = Task { await shelf.load() }
        screen.cancel()
        await screen.value
        XCTAssertNil(shelf.error)
        XCTAssertNotNil(shelf.loadedAt)
        XCTAssertFalse(shelf.entries.isEmpty)
    }

    func testAScreenThatAsksDuringALoadWaitsForThatOne() async throws {
        let shelf = try await sampleShelf()
        async let home: Void = shelf.load()
        async let bookPage: Void = shelf.load()
        _ = await (home, bookPage)
        XCTAssertFalse(shelf.entries.isEmpty)
        XCTAssertEqual(shelf.version, 1)
    }

    /// The sample reader's library, answered inside the app (ShowcaseHarness), not loaded yet.
    private func sampleShelf() async throws -> ShelfModel {
        let client = Showcase.makeClient()
        addTeardownBlock { URLProtocol.unregisterClass(ShowcaseURLProtocol.self) }
        _ = try? await client.auth.setSession(accessToken: Showcase.accessToken, refreshToken: "showcase")
        return ShelfModel(api: AuroraAPI(client: client), showing: [])
    }
}
