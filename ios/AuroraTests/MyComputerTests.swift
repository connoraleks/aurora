import XCTest
@testable import Aurora

/// The reader's own computer and the books they borrow, from end to end, with a pretend computer
/// and database at the other end (`SampleComputer`).
@MainActor
final class MyComputerTests: XCTestCase {
    private var library: LibraryStore!
    private var sample: SampleComputer!
    private var folder: URL!
    private var defaults: UserDefaults!
    private var places: BookPlaces!
    private var file: URL!
    private let me = UUID(), study = UUID(), loan = UUID()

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
        let lending = BookLendingStore(transport: sample, defaults: defaults)
        places = BookPlaces(cloud: CloudLibrary(defaults: defaults), servers: HomeServerStore(records: PlaceRecords("servers", signIns: MemorySignIns(), folder: folder)),
                            dropbox: DropboxStore(key: nil, transport: sample, records: PlaceRecords("dropbox", signIns: MemorySignIns(), folder: folder)),
                            lending: lending, defaults: defaults)
        places.connect(library: library, reader: reader ?? me, api: nil)
        // `connect` takes the real database's side, which there is none of here.
        lending.connect(library: library, reader: reader ?? me, desk: sample)
        await lending.refresh()
    }

    private var lending: BookLendingStore { places.lending }
    private var phone: UUID? { sample.now.phones[loan]?.first }

    private func borrow(open: Bool = true, days: Double = 21) async {
        let due = ISO8601DateFormatter().string(from: Date().addingTimeInterval(days * 86_400))
        sample.now.mine.loans = [.init(id: loan, bookId: UUID(), format: .ebook, title: "Winter Rooms", authors: ["Hana Voss"], ownerName: "Ana", dueAt: due, isOpen: open)]
        sample.now.lent = [loan: [file]]
        await places.lendingChanged()
    }

    private func borrowed() throws -> LocalBook { try XCTUnwrap(library.books.first { $0.loanId == loan }) }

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

    // MARK: Borrowed books

    func testBorrowReadAndReturn() async throws {
        await borrow()
        var book = try borrowed()
        XCTAssertTrue(book.isAway)
        // Nothing of it is anywhere yet.
        XCTAssertNil(phone)
        book = try await places.ready(book.id)
        XCTAssertFalse(book.isAway)
        XCTAssertTrue(book.isBorrowed)
        XCTAssertNil(book.cloudPath)
        XCTAssertNil(lending.hold(book))
        XCTAssertNotNil(phone)
        let here = LibraryStore.booksDirectory.appendingPathComponent(book.fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: here.path))

        await lending.giveBack(loan)
        XCTAssertNil(library.books.first { $0.loanId == loan })
        XCTAssertFalse(FileManager.default.fileExists(atPath: here.path))
        XCTAssertNil(phone)
    }

    func testReturnedWithNoConnectionIsToldLater() async throws {
        await borrow()
        _ = try await places.ready(try borrowed().id)
        sample.now.isOnline = false
        await lending.giveBack(loan)
        XCTAssertTrue(library.books.isEmpty)
        XCTAssertNotNil(phone)
        // Also after the app was closed, and it doesn't come back meanwhile.
        await startAgain()
        XCTAssertTrue(library.books.isEmpty)
        sample.now.isOnline = true
        await places.lendingChanged()
        XCTAssertNil(phone)
        XCTAssertTrue(library.books.isEmpty)
    }

    func testAskedForBackItGoesByItself() async throws {
        await borrow()
        let book = try await places.ready(try borrowed().id)
        // Open on screen: it stays until it's closed.
        CloudLibrary.shared.openBook = book.id
        await borrow(open: false)
        XCTAssertEqual(lending.hold(book), .returned)
        XCTAssertNotNil(library.book(id: book.id))
        XCTAssertNotNil(phone)
        CloudLibrary.shared.openBook = nil
        await places.lendingChanged()
        XCTAssertNil(library.book(id: book.id))
        XCTAssertNil(phone)
    }

    func testItsLastDayCountsWithNoConnection() async throws {
        await borrow(days: 3.0 / 86_400)
        _ = try await places.ready(try borrowed().id)
        sample.now.isOnline = false
        try await Task.sleep(for: .seconds(3.1))
        await startAgain()
        XCTAssertTrue(library.books.isEmpty)
    }

    func testSomebodyElseSigningInCannotReadIt() async throws {
        await borrow()
        let book = try await places.ready(try borrowed().id)
        places.disconnect(reader: me)
        XCTAssertEqual(lending.hold(book), .returned)
        sample.now.mine = BookLending.Mine()
        await startAgain(as: UUID())
        XCTAssertNil(library.books.first { $0.loanId == loan })
    }

    func testTheOwnersComputerIsOff() async throws {
        await borrow()
        sample.now.answers = false
        let id = try borrowed().id
        await assertFails(.notAnswering(.loan)) { _ = try await self.places.ready(id) }
        sample.now.answers = true
        sample.now.lent = [:]
        await assertFails(.gone(.loan)) { _ = try await self.places.ready(id) }
        sample.now.mine.loans[0].isOpen = false
        sample.now.tickets = [:]
        await assertFails(.letGo(.loan)) { _ = try await self.places.ready(id) }
    }
}
