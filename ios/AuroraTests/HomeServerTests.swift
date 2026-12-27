import XCTest
@testable import Aurora

/// A home server from end to end: signing in, its books, bringing them here and letting go, with a
/// pretend server at the other end (`SampleHomeServer`).
@MainActor
final class HomeServerTests: XCTestCase {
    private var library: LibraryStore!
    private var sample: SampleHomeServer!
    private var signIns: MemorySignIns!
    private var folder: URL!
    private var defaults: UserDefaults!
    private var places: BookPlaces!
    private let me = UUID()

    override func setUp() async throws {
        library = LibraryStore()
        for book in library.books { library.remove(book) }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("server-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let parts = [try SampleHomeServer.quiet(seconds: 20, in: folder, named: "one.m4a"), try SampleHomeServer.quiet(seconds: 30, in: folder, named: "two.m4a")]
        sample = SampleHomeServer(items: [
            .init(id: "a", title: "The Lantern Keeper", author: "Mara Ellison", narrator: "Ruth Vance", seconds: 50, audio: parts, ebook: try ShowcaseBook.download(),
                  chapters: [(0, "Up the stairs"), (12, "The lamp"), (35, "Morning")]),
            .init(id: "b", title: "Winter Rooms", author: "Hana Voss", seconds: 20, audio: [parts[0]]),
        ])
        signIns = MemorySignIns()
        defaults = try XCTUnwrap(UserDefaults(suiteName: "server-tests"))
        defaults.removePersistentDomain(forName: "server-tests")
        startAgain()
    }

    override func tearDown() async throws {
        places.disconnect(reader: me)
        for book in library.books { library.remove(book) }
        try? FileManager.default.removeItem(at: folder)
    }

    /// As when the app starts.
    private func startAgain() {
        places?.disconnect(reader: me)
        places = BookPlaces(cloud: CloudLibrary(defaults: defaults), servers: HomeServerStore(transport: sample, records: PlaceRecords("servers", signIns: signIns, folder: folder)), defaults: defaults)
        places.connect(library: library, reader: me, api: nil)
    }

    @discardableResult
    private func connect() async throws -> HomeServer {
        let server = try await places.servers.connect("books.local:13378", username: "sam", password: "lantern")
        await places.refresh(server.key)
        return server
    }

    private func book(_ inside: String) throws -> PlaceBook {
        try XCTUnwrap(places.servers.servers.first?.books.first { $0.inside == inside })
    }

    private func lantern() throws -> ShelfEntry {
        let id = UUID().uuidString
        let row: [String: Any] = [
            "id": UUID().uuidString, "book_id": id, "status": "reading", "progress_percent": 0, "review_has_spoilers": false, "moods": [String](),
            "spoiler_shield": true, "updated_at": "2026-12-24T09:00:00Z", "book": ["id": id, "title": "The Lantern Keeper", "authors": ["Mara Ellison"]] as [String: Any],
        ]
        return try JSONDecoder().decode(ShelfEntry.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func assertFails(_ problem: HomeServerProblem, _ work: () async throws -> Void, line: UInt = #line) async {
        do {
            try await work()
            XCTFail("It worked.", line: line)
        } catch {
            XCTAssertEqual(error as? HomeServerProblem, problem, line: line)
        }
    }

    // MARK: Signing in

    func testSigningIn() async throws {
        await assertFails(.wrongPassword) { _ = try await self.places.servers.connect("books.local", username: "sam", password: "no") }
        sample.now.answers = false
        await assertFails(.unreached) { try await self.connect() }
        XCTAssertTrue(places.servers.servers.isEmpty)
        XCTAssertTrue(signIns.ids().isEmpty)

        sample.now.answers = true
        let server = try await connect()
        XCTAssertEqual(server.reach, .ready)
        XCTAssertEqual(server.books.map(\.inside), ["a/audio", "a/ebook", "b/audio"])
        // What is written down outside the Keychain names no address, person or token.
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "json" {
            let words = try String(contentsOf: file, encoding: .utf8)
            for secret in ["books.local", "sam", "access-", "refresh-"] { XCTAssertFalse(words.contains(secret), "\(file.lastPathComponent) has \(secret)") }
        }
        // Signing in again to the same server doesn't add another.
        try await connect()
        XCTAssertEqual(places.servers.servers.count, 1)
    }

    func testItIsStillThereNextTimeAndShowsWhatItHad() async throws {
        try await connect()
        sample.now.answers = false
        startAgain()
        let server = try XCTUnwrap(places.servers.servers.first)
        XCTAssertEqual(server.books.count, 3)
        await places.refresh(server.key)
        XCTAssertEqual(server.reach, .away(.notAnswering))
        XCTAssertEqual(server.books.count, 3)
        await assertFails(.notAnswering) { try await self.places.bring(self.book("b/audio")) }
    }

    func testAnHourLaterItSignsInAgainOnce() async throws {
        let server = try await connect()
        sample.now.access = "another"
        let wanted = try book("b/audio")
        // Together, as several downloads would be.
        async let one: Void = places.refresh(server.key)
        async let two = server.cover(of: wanted, width: 100)
        _ = await (one, two)
        XCTAssertEqual(server.reach, .ready)
        XCTAssertEqual(sample.now.renewals, 1)
        // The new sign-in is the one kept.
        startAgain()
        await places.refresh(server.key)
        XCTAssertEqual(places.servers.servers.first?.reach, .ready)
        XCTAssertEqual(sample.now.renewals, 1)
    }

    func testAMonthLaterItAsksForThePassword() async throws {
        let server = try await connect()
        sample.now.access = "another"
        sample.now.refresh = "another"
        await places.refresh(server.key)
        XCTAssertEqual(server.reach, .away(.signedOut))
        try await connect()
        XCTAssertEqual(server.reach, .ready)
    }

    func testSignInsLeftFromBeforeTheAppWasDeletedGo() throws {
        signIns.write(Data("old".utf8), for: UUID())
        startAgain()
        XCTAssertTrue(signIns.ids().isEmpty)
    }

    // MARK: Bringing books here

    func testAnAudiobookComesWithItsPartsAndTheServersChapters() async throws {
        try await connect()
        let file = try await places.bring(book("a/audio"))
        XCTAssertEqual(file.title, "The Lantern Keeper")
        XCTAssertEqual(file.authors, ["Mara Ellison"])
        XCTAssertEqual(file.audio?.tracks.count, 2)
        XCTAssertEqual(file.audio?.chapters.map(\.title), ["Up the stairs", "The lamp", "Morning"])
        XCTAssertEqual(file.audio?.narrators, ["Ruth Vance"])
        XCTAssertFalse(file.isAway)
        XCTAssertEqual(places.mark(for: file), .here(.homeServer))
        XCTAssertTrue(places.arriving.isEmpty)
        // A second time it is here already.
        let asked = sample.now.asked.count
        let again = try await places.bring(book("a/audio"))
        XCTAssertEqual(again.id, file.id)
        XCTAssertEqual(sample.now.asked.count, asked)
    }

    func testABookYouTrackIsOfferedAndDownloadsWhenOpened() async throws {
        let entry = try lantern()
        places.shelfChanged([entry])
        try await connect()
        XCTAssertEqual(library.files(for: entry.id).count, 2, "the ebook and the audiobook")
        let offer = try XCTUnwrap(library.audiobook(for: entry.id))
        XCTAssertTrue(offer.isAway)
        XCTAssertEqual(places.mark(for: offer), .away(.homeServer))

        let here = try await places.ready(offer.id)
        XCTAssertEqual(here.id, offer.id)
        XCTAssertFalse(here.isAway)
        XCTAssertEqual(here.shelfEntryId, entry.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.fileURL(for: here).path))

        // Its download can go, and come back.
        places.removeDownload(here)
        XCTAssertTrue(try XCTUnwrap(library.book(id: offer.id)).isAway)
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.fileURL(for: here).path))
        let back = try await places.ready(offer.id)
        XCTAssertFalse(back.isAway)
    }

    func testABookTakenOutDoesntComeBackByItself() async throws {
        let entry = try lantern()
        places.shelfChanged([entry])
        let server = try await connect()
        places.remove(try XCTUnwrap(library.audiobook(for: entry.id)), from: library)
        await places.refresh(server.key)
        XCTAssertNil(library.audiobook(for: entry.id))
        XCTAssertNotNil(library.readable(for: entry.id))
    }

    func testTheReadersOwnFileTakesTheOffersPlace() async throws {
        let entry = try lantern()
        places.shelfChanged([entry])
        try await connect()
        guard case .added(let own) = try await BookImporter.importBook(from: SampleHomeServer.quiet(seconds: 45, in: folder, named: "own.m4a"), into: library) else { return XCTFail("not added") }
        library.link(own.id, to: entry)
        XCTAssertEqual(library.books.filter { $0.shelfEntryId == entry.id && $0.isAudio }.map(\.id), [own.id])
    }

    func testStopping() async throws {
        try await connect()
        sample.now.pace = .milliseconds(300)
        let wanted = try book("a/audio")
        let bringing = Task { try await self.places.bring(wanted) }
        for _ in 0 ..< 100 where places.arriving[wanted.id].flatMap({ $0 }) == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(places.arriving[wanted.id].flatMap { $0 })
        places.stop(wanted.id)
        do {
            _ = try await bringing.value
            XCTFail("It came anyway.")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertTrue(library.books.isEmpty)
        XCTAssertTrue(places.arriving.isEmpty)
        XCTAssertNil(places.failed[wanted.id])
    }

    func testAllOfItAndAnAccountThatMayNotDownload() async throws {
        let server = try await connect()
        sample.now.letsDownload = false
        await assertFails(.noDownloads) { try await self.places.bring(self.book("b/audio")) }
        XCTAssertEqual(server.reach, .ready, "The server is fine.")
        sample.now.letsDownload = true
        let missed = await places.bringAll(from: server.key)
        XCTAssertEqual(missed, 0)
        XCTAssertEqual(library.books.count, 3)
        XCTAssertTrue(server.books.allSatisfy { places.here($0) != nil })
    }

    // MARK: Letting go

    func testDisconnecting() async throws {
        let entry = try lantern()
        places.shelfChanged([entry])
        let server = try await connect()
        let kept = try await places.ready(try XCTUnwrap(library.readable(for: entry.id)).id)
        places.disconnect(server.key)
        XCTAssertTrue(places.servers.servers.isEmpty)
        XCTAssertTrue(signIns.ids().isEmpty)
        XCTAssertEqual(library.books.map(\.id), [kept.id], "The one downloaded stays, the offer goes.")
        XCTAssertNil(library.book(id: kept.id)?.home)
        for _ in 0 ..< 50 where !sample.now.asked.contains("POST /logout") { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(sample.now.asked.contains("POST /logout"))
        startAgain()
        XCTAssertTrue(places.servers.servers.isEmpty)
    }
}
