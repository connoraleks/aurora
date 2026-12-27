import XCTest
@testable import Aurora

/// The reader's own computer and the books they lend and borrow, from end to end, with a pretend computer
/// and database at the other end (`SampleComputer`).
@MainActor
final class MyComputerTests: XCTestCase {
    private var library: LibraryStore!
    private var sample: SampleComputer!
    private var folder: URL!
    private var defaults: UserDefaults!
    private var places: BookPlaces!
    private var file: URL!
    private let me = UUID(), study = UUID(), dune = UUID(), ana = UUID()

    override func setUp() async throws {
        library = LibraryStore()
        for book in library.books { library.remove(book) }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("computer-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = try ShowcaseBook.download()
        sample = SampleComputer()
        sample.now.items = [.init(key: "a", title: "The Lantern Keeper", author: "Mara Ellison", files: [file])]
        sample.now.mine = BookLending.Mine(canLend: true, computers: [.init(id: study, name: "Study", reachesOut: true)])
        defaults = try XCTUnwrap(UserDefaults(suiteName: "computer-tests"))
        defaults.removePersistentDomain(forName: "computer-tests")
        await startAgain()
    }

    override func tearDown() async throws {
        places.disconnect(reader: me)
        for book in library.books { library.remove(book) }
        try? FileManager.default.removeItem(at: folder)
    }

    /// As when the app starts, or somebody else signs in.
    private func startAgain(as reader: UUID? = nil) async {
        places?.disconnect(reader: me)
        let lending = BookLendingStore(transport: sample, defaults: defaults, pace: .init(beat: .milliseconds(20), patience: .seconds(5), silence: 0.2))
        places = BookPlaces(cloud: CloudLibrary(defaults: defaults), servers: HomeServerStore(records: PlaceRecords("servers", signIns: MemorySignIns(), folder: folder)),
                            dropbox: DropboxStore(key: nil, transport: sample, records: PlaceRecords("dropbox", signIns: MemorySignIns(), folder: folder)),
                            lending: lending, defaults: defaults)
        places.connect(library: library, reader: reader ?? me, api: nil)
        // `connect` takes the real database's side, which there is none of here.
        lending.connect(library: library, reader: reader ?? me, desk: sample)
        await lending.refresh()
    }

    private var lending: BookLendingStore { places.lending }

    /// Ana's book, opened from the club's library, where it gets its row.
    private func borrow() throws -> LocalBook {
        sample.now.shared = [dune: [file]]
        let book = BookLending.File(id: dune, format: .ebook, copies: 1, free: 1, ownerId: ana, readers: [], myRequest: nil, requests: nil,
                                    book: .init(id: UUID(), title: "The Lantern Keeper", authors: ["Mara Ellison"], publishedYear: nil, coverUrl: nil))
        return try XCTUnwrap(places.borrowed(book, from: "Ana"))
    }

    /// The same, saved here for some days.
    private func save(days: Double = 3) async throws -> LocalBook {
        let row = try borrow()
        sample.now.allowed = [dune: day(days)]
        try await lending.takeOffline(dune)
        return try await places.ready(row.id)
    }

    private func day(_ days: Double) -> String { ISO8601DateFormatter().string(from: Date().addingTimeInterval(days * 86_400)) }

    /// Your own book, here, and shared with one copy.
    private func share(readers: [BookLending.Reader] = []) async throws -> LocalBook {
        let id = UUID()
        var book = LocalBook(id: UUID(), fileName: "mine.epub", title: "Dune", authors: [], identifier: nil, isbn13: nil, coverFileName: nil, addedAt: Date(), bookKey: "mine")
        book.auroraBookId = id
        library.add(book)
        sample.now.mine.lent = [.init(fileId: dune, bookId: id, format: .ebook, copies: 1, readers: readers)]
        await places.lendingChanged()
        return book
    }

    private func leo(days: Double? = nil) -> BookLending.Reader { .init(userId: UUID(), name: "Leo", offlineUntil: days.map(day), isWanted: false) }

    private func soon(_ what: String, line: UInt = #line, _ isSo: () -> Bool) async throws {
        for _ in 0 ..< 200 where !isSo() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(isSo(), what, line: line)
    }

    private var savedFiles: Int { (try? FileManager.default.contentsOfDirectory(atPath: LibraryStore.booksDirectory.path).filter { !$0.hasPrefix(".") }.count) ?? 0 }

    private func assertFails(_ problem: ComputerProblem, _ work: () async throws -> Void, line: UInt = #line) async {
        do {
            try await work()
            XCTFail("It worked.", line: line)
        } catch {
            XCTAssertEqual(error as? ComputerProblem, problem, line: line)
        }
    }

    // MARK: Your computer

    func testItsBooksComeStraightFromIt() async throws {
        let computer = try XCTUnwrap(lending.computers.first)
        await places.refresh(computer.key)
        XCTAssertEqual(computer.reach, .ready)
        let here = try await places.bring(try XCTUnwrap(computer.books.first))
        XCTAssertFalse(here.isAway)
        XCTAssertFalse(here.isBorrowed)
        XCTAssertEqual(here.home, computer.key)
        XCTAssertEqual(sample.now.asked.suffix(2), ["GET /books/a", "GET /books/a/1"])
        XCTAssertEqual(sample.now.given, 1)
    }

    func testAnHourLaterItAsksForANewTicketOnce() async throws {
        let computer = try XCTUnwrap(lending.computers.first)
        await places.refresh(computer.key)
        sample.now.tickets = [:]
        await places.refresh(computer.key)
        XCTAssertEqual(computer.reach, .ready)
        XCTAssertEqual(sample.now.given, 2)
        // Off, and then disconnected on another device.
        sample.now.answers = false
        await places.refresh(computer.key)
        XCTAssertEqual(computer.reach, .away(.notAnswering))
        sample.now.answers = true
        sample.now.tickets = [:]
        sample.now.mine.computers = []
        await places.refresh(computer.key)
        XCTAssertEqual(computer.reach, .away(.signedOut))
        await places.lendingChanged()
        XCTAssertTrue(lending.computers.isEmpty)
    }

    func testAnAddressWithoutHTTPSOutsideTheHomeIsNotAsked() async throws {
        let other = SampleComputer()
        other.now.mine = sample.now.mine
        other.now.address = "http://books.example.com"
        let client = ComputerClient(.computer, transport: other) { [study] in try await other.ticket(computer: study) }
        await assertFails(.notAnswering(.computer)) { _ = try await client.books() }
        XCTAssertTrue(other.now.asked.isEmpty)
    }

    func testDisconnectingItKeepsWhatIsHere() async throws {
        let computer = try XCTUnwrap(lending.computers.first)
        await places.refresh(computer.key)
        try await places.bring(try XCTUnwrap(computer.books.first))
        places.disconnect(computer.key)
        XCTAssertTrue(lending.computers.isEmpty)
        XCTAssertEqual(library.books.count, 1)
        XCTAssertNil(library.books[0].sourceKey)
    }

    func testAnICloudBookGoesThereInParts() async throws {
        let big = folder.appendingPathComponent("Big.epub")
        let bytes = Data((0 ..< 9_000_000).map { UInt8(truncatingIfNeeded: $0) })
        try bytes.write(to: big)
        sample.now.takesAtOnce = 3_000_000
        let client = ComputerClient(.computer, transport: sample) { [desk = sample!, study] in try await desk.ticket(computer: study) }
        try await client.put(big, as: "Big: one.epub")
        XCTAssertEqual(sample.now.copies["Big: one.epub"], bytes)
    }

    // MARK: Reading a clubmate's book

    func testItIsReadFromItsOwnersComputerAndNothingIsSaved() async throws {
        let before = savedFiles
        let book = try borrow()
        XCTAssertTrue(book.isAway)
        XCTAssertEqual(book.lentBy, "Ana")
        XCTAssertEqual(try borrow().id, book.id)

        let copy = try XCTUnwrap(lending.copy(for: book))
        XCTAssertEqual(copy.kind, .borrowed)
        XCTAssertTrue(copy.isWaiting)
        copy.claim(.reader)
        let isOpen = await copy.isReady()
        XCTAssertTrue(isOpen)
        XCTAssertEqual(sample.now.open, [dune])
        let source = try XCTUnwrap(lending.remote(book)?.source)
        XCTAssertEqual(try source.read(0 ..< source.size), try Data(contentsOf: file))
        XCTAssertEqual(library.book(id: book.id)?.isAway, true)
        XCTAssertEqual(savedFiles, before)
        // It says so for as long as it's open.
        try await soon("It never said it was still open.") { self.sample.now.beats > 2 }

        copy.release(.reader)
        XCTAssertNil(lending.remote(book))
        try await soon("The copy was never given up.") { self.sample.now.open.isEmpty }
    }

    func testItsOwnerOpensItAndItClosesHere() async throws {
        let copy = try XCTUnwrap(lending.copy(for: try borrow()))
        var told = 0
        copy.claim(.reader) { told += 1 }
        copy.claim(.player) { told += 1 }
        _ = await copy.isReady()
        sample.now.refuses = [dune: .init(isOpen: false, why: .owner)]
        try await soon("It stayed open.") { copy.phase == .closed(.why(.owner, [])) }
        XCTAssertEqual(told, 2)
        XCTAssertFalse(copy.isHeld)
        XCTAssertNil(copy.remote)
        XCTAssertEqual(copy.closedWords, "Ana opened this one, so it closed here. Your place is saved.")
        // Free again, it opens again.
        sample.now.refuses = [:]
        copy.claim(.reader)
        let isOpen = await copy.isReady()
        XCTAssertTrue(isOpen)
    }

    func testSomebodyElseHasIt() async throws {
        let copy = try XCTUnwrap(lending.copy(for: try borrow()))
        sample.now.refuses = [dune: .init(isOpen: false, why: .inUse, readers: [leo()])]
        copy.claim(.reader)
        let isOpen = await copy.isReady()
        XCTAssertFalse(isOpen)
        XCTAssertEqual(copy.closedWords, "Leo has this open. Try again when it's free.")
        XCTAssertFalse(sample.now.asked.contains("GET /books/borrowed"))
    }

    func testItClosesWhenTheConnectionStaysGone() async throws {
        let copy = try XCTUnwrap(lending.copy(for: try borrow()))
        copy.claim(.reader)
        _ = await copy.isReady()
        sample.now.isOnline = false
        try await soon("It stayed open.") { copy.phase == .closed(.lost) }
    }

    func testTheOwnersComputerIsOff() async throws {
        let copy = try XCTUnwrap(lending.copy(for: try borrow()))
        sample.now.answers = false
        copy.claim(.reader)
        let isOpen = await copy.isReady()
        XCTAssertFalse(isOpen)
        XCTAssertEqual(copy.closedWords, ComputerProblem.notAnswering(.loan).errorDescription)
        // Nobody is kept waiting for a copy that can't be read.
        try await soon("The copy was kept.") { self.sample.now.open.isEmpty }
    }

    func testABorrowedFileIsReadInPiecesWithANewTicketWhenItsHourIsOver() async throws {
        let big = folder.appendingPathComponent("Big.cbz")
        let bytes = Data((0 ..< 1_000_000).map { UInt8(truncatingIfNeeded: $0 / 7) })
        try bytes.write(to: big)
        sample.now.shared = [dune: [big]]
        sample.now.open = [dune]
        let client = ComputerClient(.loan, transport: sample) { [sample = sample!, dune] in try await sample.ticket(file: dune, phone: UUID()) }
        let files = try await client.borrowed()
        let found = try XCTUnwrap(files.first)
        XCTAssertEqual(found.size, 1_000_000)
        for range in [Int64(0) ..< 10, 999_990 ..< 1_000_000, 65_530 ..< 65_550, 100_000 ..< 700_000] {
            let read = try await RemoteFile.waiting { try found.read(range) }
            XCTAssertEqual(read, bytes.subdata(in: Int(range.lowerBound) ..< Int(range.upperBound)))
        }
        sample.now.tickets = [:]
        let asked = sample.now.given
        let read = try await RemoteFile.waiting { try found.read(800_000 ..< 900_000) }
        XCTAssertEqual(read, bytes.subdata(in: 800_000 ..< 900_000))
        XCTAssertEqual(sample.now.given, asked + 1)
        // Its owner has it now: there is no other ticket.
        sample.now.tickets = [:]
        sample.now.open = []
        await assertFails(.letGo(.loan)) { _ = try await RemoteFile.waiting { try found.read(720_000 ..< 730_000) } }
        found.close()
        await assertFails(.letGo(.loan)) { _ = try await RemoteFile.waiting { try found.read(0 ..< 10) } }
    }

    // MARK: Your own, shared

    func testYourOwnOpensAtOnceAndIsCounted() async throws {
        let book = try await share(readers: [leo()])
        let copy = try XCTUnwrap(lending.copy(for: book))
        XCTAssertEqual(copy.kind, .mine(isOut: false))
        copy.claim(.reader)
        XCTAssertEqual(copy.phase, .open)
        try await soon("It was never counted.") { self.sample.now.open == [self.dune] }
        // No connection doesn't close a book that is yours and here.
        sample.now.isOnline = false
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(copy.phase, .open)
        copy.release(.reader)
    }

    func testYourOwnWaitsWhileYouLentTheOnlyCopy() async throws {
        let out = leo(days: 3)
        let book = try await share(readers: [out])
        let copy = try XCTUnwrap(lending.copy(for: book))
        XCTAssertEqual(copy.kind, .mine(isOut: true))
        XCTAssertTrue(copy.isWaiting)
        sample.now.refuses = [dune: .init(isOpen: false, why: .offline, readers: [out])]
        copy.claim(.reader)
        let isOpen = await copy.isReady()
        XCTAssertFalse(isOpen)
        // Back early: the database knows before this phone does.
        sample.now.refuses = [:]
        copy.claim(.reader)
        let isBack = await copy.isReady()
        XCTAssertTrue(isBack)
        copy.release(.reader)
    }

    func testABookNobodyBorrowsIsNotCounted() async throws {
        let book = try await share()
        sample.now.mine.lent = []
        await places.lendingChanged()
        XCTAssertNil(lending.copy(for: book))
    }

    // MARK: Offline

    func testTakeItOfflineReadAndReturn() async throws {
        let row = try borrow()
        do {
            try await lending.takeOffline(dune)
            XCTFail("Nobody said yes.")
        } catch {}
        XCTAssertTrue(sample.now.saved.isEmpty)

        let book = try await save()
        XCTAssertEqual(book.id, row.id)
        XCTAssertFalse(book.isAway)
        XCTAssertTrue(book.isBorrowed)
        XCTAssertNil(book.cloudPath)
        let here = LibraryStore.booksDirectory.appendingPathComponent(book.fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: here.path))
        // It opens with no connection, and asks nobody.
        sample.now.isOnline = false
        let copy = try XCTUnwrap(lending.copy(for: book))
        copy.claim(.reader)
        let isOpen = await copy.isReady()
        XCTAssertTrue(isOpen)
        XCTAssertTrue(sample.now.open.isEmpty)
        copy.release(.reader)
        sample.now.isOnline = true

        await lending.giveBack(dune)
        // The file goes. The row stays, with your place in it.
        XCTAssertEqual(library.book(id: book.id)?.isAway, true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: here.path))
        XCTAssertTrue(sample.now.saved.isEmpty)
    }

    func testReturnedWithNoConnectionIsToldLater() async throws {
        let book = try await save()
        sample.now.isOnline = false
        await lending.giveBack(dune)
        XCTAssertEqual(library.book(id: book.id)?.isAway, true)
        XCTAssertEqual(sample.now.saved, [dune])
        // Also after the app was closed, and it isn't yours again meanwhile.
        await startAgain()
        XCTAssertNil(lending.offline(dune))
        sample.now.isOnline = true
        await places.lendingChanged()
        XCTAssertTrue(sample.now.saved.isEmpty)
        XCTAssertNil(lending.offline(dune))
    }

    func testAskedForBackItGoesByItself() async throws {
        let book = try await save()
        // Open on screen: it stays until it's closed.
        let copy = try XCTUnwrap(lending.copy(for: book))
        copy.claim(.reader)
        sample.now.mine.offline[0].keep = false
        await places.lendingChanged()
        XCTAssertEqual(library.book(id: book.id)?.isAway, false)
        XCTAssertEqual(sample.now.saved, [dune])
        copy.release(.reader)
        await places.lendingChanged()
        XCTAssertEqual(library.book(id: book.id)?.isAway, true)
        XCTAssertTrue(sample.now.saved.isEmpty)
    }

    func testItsDaysEndWithNoConnection() async throws {
        let book = try await save(days: 3.0 / 86_400)
        let copy = try XCTUnwrap(lending.copy(for: book))
        copy.claim(.reader)
        XCTAssertFalse(copy.isWaiting && copy.phase == .idle)
        sample.now.isOnline = false
        try await soon("It stayed open.") { copy.phase == .closed(.daysOver) }
        await startAgain()
        XCTAssertEqual(library.book(id: book.id)?.isAway, true)
    }

    func testSomebodyElseSigningInCannotReadIt() async throws {
        let book = try await save()
        places.disconnect(reader: me)
        XCTAssertNil(lending.offline(book))
        sample.now.mine = BookLending.Mine()
        await startAgain(as: UUID())
        XCTAssertNotEqual(library.book(id: book.id)?.isAway, false)
    }

    func testItsOwnersComputerIsOffWhenItIsSaved() async throws {
        let id = try borrow().id
        sample.now.allowed = [dune: day(3)]
        try await lending.takeOffline(dune)
        sample.now.answers = false
        await assertFails(.notAnswering(.loan)) { _ = try await self.places.ready(id) }
        sample.now.answers = true
        sample.now.shared = [:]
        await assertFails(.gone(.loan)) { _ = try await self.places.ready(id) }
        sample.now.saved = []
        sample.now.tickets = [:]
        await assertFails(.letGo(.loan)) { _ = try await self.places.ready(id) }
    }
}
