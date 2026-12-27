import XCTest
@testable import Aurora

/// Dropbox: signing in on its page, which files are books, and bringing them here, with a pretend
/// Dropbox at the other end (`SampleDropbox`).
final class DropboxRulesTests: XCTestCase {
    private let key = PlaceKey(kind: .dropbox, id: UUID())

    private func file(_ path: String, _ size: Int64 = 10) -> Dropbox.Entry {
        .init(tag: "file", id: "id:" + path.replacingOccurrences(of: "/", with: "_"), name: (path as NSString).lastPathComponent, path: path.lowercased(), size: size)
    }

    private func folder(_ path: String) -> Dropbox.Entry {
        .init(tag: "folder", id: "id:" + path.replacingOccurrences(of: "/", with: "_"), name: (path as NSString).lastPathComponent, path: path.lowercased())
    }

    func testSigningInNeedsNoSecret() throws {
        let visit = Dropbox.Visit(key: "abc")
        let asked = Dictionary(uniqueKeysWithValues: try XCTUnwrap(URLComponents(url: visit.page, resolvingAgainstBaseURL: false)?.queryItems).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(visit.page.host, "www.dropbox.com")
        XCTAssertEqual(asked["redirect_uri"], "db-abc://2/token")
        XCTAssertEqual(asked["token_access_type"], "offline")
        XCTAssertEqual(asked["code_challenge_method"], "S256")
        XCTAssertEqual(asked["code_challenge"], Dropbox.Visit.fingerprint(visit.verifier))
        XCTAssertFalse(visit.page.absoluteString.contains(visit.verifier))
        XCTAssertTrue((43 ... 128).contains(visit.verifier.count))
        XCTAssertNotEqual(visit.verifier, Dropbox.Visit(key: "abc").verifier)
        // The example in the standard (RFC 7636).
        XCTAssertEqual(Dropbox.Visit.fingerprint("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testTheWayBack() throws {
        let visit = Dropbox.Visit(key: "abc")
        func back(_ query: String) throws -> String? { try visit.code(from: XCTUnwrap(URL(string: "db-abc://2/token?\(query)"))) }
        XCTAssertEqual(try back("code=c1&state=\(visit.state)"), "c1")
        XCTAssertNil(try back("error=access_denied&state=\(visit.state)"))
        XCTAssertThrowsError(try back("code=c1&state=other"))
        XCTAssertThrowsError(try back("code=c1"))
        XCTAssertThrowsError(try back("error=server_error&state=\(visit.state)"))
    }

    func testWhichFilesAreBooks() {
        let books = Dropbox.books([
            file("/Piranesi.epub"), file("/Saga 012.cbz"), file("/notes.txt"), file("/.hidden.epub"), file("/Emma.m4b"), file("/Loose.mp3"),
            folder("/Dune (Unabridged)"), file("/Dune (Unabridged)/01.mp3"), file("/Dune (Unabridged)/02.mp3", 20), file("/Dune (Unabridged)/cover.jpg"),
            folder("/Audio"), folder("/Audio/Circe"), folder("/Audio/Circe/CD 1"), folder("/Audio/Circe/CD 2"),
            file("/Audio/Circe/CD 1/01.mp3"), file("/Audio/Circe/CD 2/01.mp3"),
        ], in: key)
        XCTAssertEqual(books.map(\.title), ["Circe", "Dune", "Emma", "Loose", "Piranesi", "Saga #12"])
        XCTAssertEqual(books.map(\.format), [.audiobook, .audiobook, .audiobook, .audiobook, .ebook, .comic])
        XCTAssertEqual(books.map(\.size), [20, 30, 10, 10, 10, 10])
        XCTAssertTrue(books.allSatisfy { $0.key == key })
        XCTAssertTrue(Dropbox.item(books[0]).isFolder)
        XCTAssertFalse(Dropbox.item(books[2]).isFolder)
    }

    func testAnAudiobooksParts() {
        let parts = Dropbox.parts([
            folder("/Circe"), file("/Circe/CD 1/01.mp3"), file("/Circe/CD 2/01.mp3"), file("/Circe/back.jpg"), file("/Circe/Cover.JPG"), file("/Circe/readme.pdf"),
            file("/Circe/Extras/talk.mp3"),
        ])
        XCTAssertEqual(parts.map(\.place), [["cd 1", "01.mp3"], ["cd 2", "01.mp3"], ["Cover.jpg"]])
        XCTAssertTrue(Dropbox.parts([folder("/Circe"), file("/Circe/readme.pdf")]).isEmpty)
    }

    func testAFileIsAskedForByIdAlone() {
        XCTAssertEqual(Dropbox.file("id:aB_-9\"\n").value(forHTTPHeaderField: "Dropbox-API-Arg"), #"{"path":"id:aB_-9"}"#)
        XCTAssertTrue(Dropbox.isGone(Data(#"{"error_summary":"path/not_found/.."}"#.utf8)))
        XCTAssertFalse(Dropbox.isGone(Data(#"{"error_summary":"path/restricted_content/"}"#.utf8)))
    }
}

@MainActor
final class DropboxTests: XCTestCase {
    private var library: LibraryStore!
    private var sample: SampleDropbox!
    private var signIns: MemorySignIns!
    private var folder: URL!
    private var defaults: UserDefaults!
    private var places: BookPlaces!
    private let me = UUID()

    override func setUp() async throws {
        library = LibraryStore()
        for book in library.books { library.remove(book) }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("dropbox-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let part = try SampleHomeServer.quiet(seconds: 20, in: folder, named: "one.m4a"), other = try SampleHomeServer.quiet(seconds: 30, in: folder, named: "two.m4a")
        sample = SampleDropbox(items: [
            .init(path: "/The Lantern Keeper.epub", file: try ShowcaseBook.download()),
            .init(path: "/Circe"), .init(path: "/Circe/CD 1"), .init(path: "/Circe/CD 2"),
            .init(path: "/Circe/CD 1/01 The island.m4a", file: part), .init(path: "/Circe/CD 2/01 The witch.m4a", file: other),
        ])
        signIns = MemorySignIns()
        defaults = try XCTUnwrap(UserDefaults(suiteName: "dropbox-tests"))
        defaults.removePersistentDomain(forName: "dropbox-tests")
        startAgain()
    }

    override func tearDown() async throws {
        places.disconnect(reader: me)
        for book in library.books { library.remove(book) }
        try? FileManager.default.removeItem(at: folder)
    }

    private func startAgain(key: String? = "k") {
        places?.disconnect(reader: me)
        let none = HomeServerStore(transport: SampleHomeServer(), records: PlaceRecords("servers", signIns: MemorySignIns(), folder: folder))
        let dropbox = DropboxStore(key: key, transport: sample, records: PlaceRecords("dropbox", signIns: signIns, folder: folder))
        places = BookPlaces(cloud: CloudLibrary(defaults: defaults), servers: none, dropbox: dropbox, defaults: defaults)
        places.connect(library: library, reader: me, api: nil)
    }

    @discardableResult
    private func connect() async throws -> DropboxPlace {
        let connected = try await places.dropbox.connect { self.sample.visit($0) }
        let place = try XCTUnwrap(connected)
        await places.refresh(place.key)
        return place
    }

    func testConnectingAndComingBack() async throws {
        XCTAssertTrue(places.dropbox.isOffered)
        let place = try await connect()
        XCTAssertEqual(place.email, "sam@example.com")
        XCTAssertEqual(place.reach, .ready)
        // Six entries, three to a page.
        XCTAssertEqual(place.books.map(\.title), ["Circe", "The Lantern Keeper"])
        XCTAssertEqual(signIns.ids(), [place.id])
        // The files beside the library name the books and no sign-in.
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "json" {
            let words = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(words.contains("access-") || words.contains("refresh") || words.contains("sam@"), file.lastPathComponent)
        }

        sample.now.answers = false
        startAgain()
        XCTAssertEqual(places.dropbox.place?.books.count, 2)
        await places.refresh(place.key)
        XCTAssertEqual(places.dropbox.place?.reach, .away(.notAnswering))
        XCTAssertEqual(places.dropbox.place?.books.count, 2)
    }

    /// As a phone does that comes back from another app with a code, or changes networks.
    func testTheConnectionDropsWhileConnecting() async throws {
        sample.now.drops = ["/oauth2/token": 1, "/2/users/get_current_account": 1, "/2/files/list_folder": 1]
        let place = try await connect()
        XCTAssertEqual(place.email, "sam@example.com")
        XCTAssertEqual(place.reach, .ready)
        XCTAssertEqual(place.books.count, 2)
        // Later too: iOS sends nothing again by itself that isn't a plain GET.
        sample.now.drops = ["/2/files/list_folder/continue": 1]
        await places.refresh(place.key)
        XCTAssertEqual(place.reach, .ready)
    }

    func testItSaysSoWhenItCannotConnect() async throws {
        sample.now.answers = false
        do {
            try await connect()
            XCTFail("It worked.")
        } catch { XCTAssertEqual(error as? DropboxProblem, .notAnswering) }
        XCTAssertNil(places.dropbox.place)
    }

    func testNoFolderIsAnEmptyOne() async throws {
        sample.now.hasFolder = false
        let place = try await connect()
        XCTAssertEqual(place.reach, .ready)
        XCTAssertTrue(place.books.isEmpty)
        sample.now.hasFolder = true
        await places.refresh(place.key)
        XCTAssertEqual(place.books.count, 2)
    }

    func testSayingNo() async throws {
        let place = try await places.dropbox.connect { self.sample.visit($0, agrees: false) }
        XCTAssertNil(place)
        XCTAssertNil(places.dropbox.place)
        XCTAssertTrue(signIns.ids().isEmpty)
    }

    func testABuildWithoutTheKeyHasNoDropbox() {
        startAgain(key: nil)
        XCTAssertFalse(places.dropbox.isOffered)
        XCTAssertFalse(places.keys.contains { $0.kind == .dropbox })
    }

    func testBringingBooksHere() async throws {
        let place = try await connect()
        let ebook = try await places.bring(XCTUnwrap(place.books.last))
        XCTAssertFalse(ebook.isAway)
        XCTAssertEqual(places.mark(for: ebook), .here(.dropbox))

        let circe = try await places.bring(XCTUnwrap(place.books.first))
        XCTAssertEqual(circe.title, "Circe")
        XCTAssertEqual(circe.audio?.tracks.count, 2)
        XCTAssertEqual(circe.audio?.totalSeconds ?? 0, 50, accuracy: 1)

        // The download goes and comes back.
        places.removeDownload(circe)
        let away = try XCTUnwrap(library.book(id: circe.id))
        XCTAssertTrue(away.isAway)
        let again = try await places.ready(circe.id)
        XCTAssertFalse(again.isAway)
    }

    func testItsHoursRunOutAndItIsTakenAway() async throws {
        let place = try await connect()
        sample.now.access = "another"
        await places.refresh(place.key)
        XCTAssertEqual(place.reach, .ready)
        XCTAssertEqual(sample.now.renewals, 1)

        sample.now.isAllowed = false
        await places.refresh(place.key)
        XCTAssertEqual(place.reach, .away(.signedOut))
        // Signing in again is the same place, with its books.
        sample.now.isAllowed = true
        let same = try await connect()
        XCTAssertEqual(same.id, place.id)
        XCTAssertEqual(same.reach, .ready)
    }

    func testABookThatIsGone() async throws {
        let place = try await connect()
        let book = try XCTUnwrap(place.books.last)
        sample.now.items.removeFirst()
        do {
            try await places.bring(book)
            XCTFail("It worked.")
        } catch { XCTAssertEqual(error as? DropboxProblem, .gone) }
        // One book says nothing about Dropbox.
        XCTAssertEqual(place.reach, .ready)
    }

    func testLettingGo() async throws {
        let place = try await connect()
        let kept = try await places.bring(XCTUnwrap(place.books.last))
        places.disconnect(place.key)
        XCTAssertNil(places.dropbox.place)
        XCTAssertTrue(signIns.ids().isEmpty)
        XCTAssertNil(library.book(id: kept.id)?.sourceKey)
        XCTAssertEqual(library.book(id: kept.id)?.isAway, false)
        // It ends the sign-in there too.
        for _ in 0 ..< 50 where !sample.now.asked.contains("/2/auth/token/revoke") { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(sample.now.asked.contains("/2/auth/token/revoke"))
    }
}
