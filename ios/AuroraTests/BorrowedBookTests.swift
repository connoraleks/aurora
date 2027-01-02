import XCTest
@testable import Aurora

/// The books the reader lends and borrows, from end to end, with a pretend iCloud and database at the
/// other end (`SampleShares`).
@MainActor
final class BorrowedBookTests: XCTestCase {
    private var library: LibraryStore!
    private var sample: SampleShares!
    private var folder: URL!
    private var defaults: UserDefaults!
    private var places: BookPlaces!
    private var file: URL!
    private let me = UUID(), dune = UUID(), ana = UUID(), lantern = UUID()

    override func setUp() async throws {
        library = LibraryStore()
        for book in library.books { library.remove(book) }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("borrowed-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = try ShowcaseBook.download()
        sample = SampleShares()
        sample.now.mine = BookLending.Mine(canLend: true)
        defaults = try XCTUnwrap(UserDefaults(suiteName: "borrowed-tests"))
        defaults.removePersistentDomain(forName: "borrowed-tests")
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
        let lending = BookLendingStore(cloud: sample, defaults: defaults, pace: .init(beat: .milliseconds(20), ownBeat: .milliseconds(20), patience: .seconds(5), silence: 0.2))
        places = BookPlaces(cloud: CloudLibrary(defaults: defaults), servers: HomeServerStore(records: PlaceRecords("servers", signIns: MemorySignIns(), folder: folder)),
                            dropbox: DropboxStore(key: nil, records: PlaceRecords("dropbox", signIns: MemorySignIns(), folder: folder)),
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
        return try XCTUnwrap(places.borrowed(copy(dune), from: "Ana"))
    }

    /// A member's copy of the book, in the club's library.
    private func copy(_ id: UUID) -> BookLending.File {
        BookLending.File(id: id, format: .ebook, free: true, ownerId: ana, readers: [], myRequest: nil, requests: nil,
                         book: .init(id: lantern, title: "The Lantern Keeper", authors: ["Mara Ellison"], publishedYear: nil, coverUrl: nil))
    }

    /// The same, saved here for some days.
    private func save(days: Double = 3) async throws -> LocalBook {
        let row = try borrow()
        sample.now.allowed = [dune: day(days)]
        try await lending.takeOffline(dune)
        return try await places.ready(row.id)
    }

    private func day(_ days: Double) -> String { ISO8601DateFormatter().string(from: Date().addingTimeInterval(days * 86_400)) }

    /// Your own book, here, and shared.
    private func share(readers: [BookLending.Reader] = []) async throws -> LocalBook {
        let id = UUID()
        var book = LocalBook(id: UUID(), fileName: "mine.epub", title: "Dune", authors: [], identifier: nil, isbn13: nil, coverFileName: nil, addedAt: Date(), bookKey: "mine")
        book.auroraBookId = id
        library.add(book)
        sample.now.mine.lent = [.init(fileId: dune, cloudKey: UUID(), bookId: id, format: .ebook, readers: readers)]
        await places.lendingChanged()
        return book
    }

    private func leo(days: Double? = nil) -> BookLending.Reader { .init(userId: UUID(), name: "Leo", offlineUntil: days.map(day), isWanted: false) }

    private func soon(_ what: String, line: UInt = #line, _ isSo: () -> Bool) async throws {
        for _ in 0 ..< 200 where !isSo() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(isSo(), what, line: line)
    }

    private var savedFiles: Int { (try? FileManager.default.contentsOfDirectory(atPath: LibraryStore.booksDirectory.path).filter { !$0.hasPrefix(".") }.count) ?? 0 }

    private func assertFails(_ problem: CloudProblem, _ work: () async throws -> Void, line: UInt = #line) async {
        do {
            try await work()
            XCTFail("It worked.", line: line)
        } catch {
            XCTAssertEqual(error as? CloudProblem, problem, line: line)
        }
    }

    // MARK: Reading a clubmate's book

    func testItIsReadFromItsOwnersICloudAndNothingIsSaved() async throws {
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
        XCTAssertTrue(sample.now.asked.isEmpty)
    }

    func testAnotherMembersCopyOpensWhenThisOneIsTaken() async throws {
        let book = try borrow(), leos = UUID()
        library.update(book.id) {
            $0.lastLocatorJSON = #"{"v":2,"index":3,"offset":40}"#
            $0.percent = 42
        }
        sample.now.shared[leos] = [file]
        sample.now.instead = [dune: (leos, "Leo")]
        let copy = try XCTUnwrap(lending.copy(for: book))
        copy.claim(.reader)
        let isOpen = await copy.isReady()
        XCTAssertTrue(isOpen)
        XCTAssertEqual(sample.now.open, [leos])
        XCTAssertNotNil(lending.remote(book)?.source)
        // The same row, as far in as before.
        let row = try XCTUnwrap(library.book(id: book.id))
        XCTAssertEqual(row.borrowedFile, leos)
        XCTAssertEqual(row.lentBy, "Leo")
        XCTAssertEqual(row.percent, 42)
        XCTAssertNil(row.lastLocatorJSON)
        // It is Leo's word that counts now.
        sample.now.refuses = [leos: .init(isOpen: false, why: .owner)]
        try await soon("It stayed open.") { copy.phase == .closed(.why(.owner, [])) }
        XCTAssertEqual(copy.closedWords, "Leo opened this one, so it closed here. Your place is saved.")
        XCTAssertTrue(lending.copy(for: row) === copy)
        XCTAssertEqual(copy.fileId, leos)
    }

    func testOneRowDoesForEveryMembersCopy() async throws {
        let row = try borrow()
        library.update(row.id) { $0.auroraBookId = lantern }
        let other = UUID()
        let same = try XCTUnwrap(places.borrowed(self.copy(other), from: "Leo"))
        XCTAssertEqual(same.id, row.id)
        XCTAssertEqual(same.borrowedFile, other)
        XCTAssertEqual(same.lentBy, "Leo")
        // One that is open stays what it is.
        sample.now.shared[other] = [file]
        let open = try XCTUnwrap(lending.copy(for: same))
        open.claim(.reader)
        XCTAssertEqual(places.borrowed(self.copy(dune), from: "Ana")?.borrowedFile, other)
        open.release(.reader)
    }

    func testItClosesWhenTheConnectionStaysGone() async throws {
        let copy = try XCTUnwrap(lending.copy(for: try borrow()))
        copy.claim(.reader)
        _ = await copy.isReady()
        sample.now.isOnline = false
        try await soon("It stayed open.") { copy.phase == .closed(.lost) }
    }

    func testICloudDoesNotAnswer() async throws {
        let copy = try XCTUnwrap(lending.copy(for: try borrow()))
        sample.now.trouble = .notAnswering
        copy.claim(.reader)
        let isOpen = await copy.isReady()
        XCTAssertFalse(isOpen)
        XCTAssertEqual(copy.closedWords, CloudProblem.notAnswering.errorDescription)
        // Nobody is kept waiting for a copy that can't be read.
        try await soon("The copy was kept.") { self.sample.now.open.isEmpty }
    }

    func testNotSignedInToICloud() async throws {
        let copy = try XCTUnwrap(lending.copy(for: try borrow()))
        sample.now.trouble = .signedOut
        copy.claim(.reader)
        let isOpen = await copy.isReady()
        XCTAssertFalse(isOpen)
        XCTAssertEqual(copy.closedWords, "Books in your club's library are shared through iCloud. In the Settings app, sign in to iCloud first.")
    }

    func testABorrowedFileIsReadInPieces() async throws {
        let big = folder.appendingPathComponent("Big.cbz")
        let bytes = Data((0 ..< 1_000_000).map { UInt8(truncatingIfNeeded: $0 / 7) })
        try bytes.write(to: big)
        sample.now.shared = [dune: [big]]
        sample.now.piece = 65_536
        let answer = try await sample.openFile(dune, phone: UUID())
        let copy = try await sample.join(try XCTUnwrap(answer.address))
        XCTAssertEqual(copy.files, [.init(ext: "cbz", size: 1_000_000)])
        let found = RemoteFile(0, of: copy)
        for range in [Int64(0) ..< 10, 999_990 ..< 1_000_000, 65_530 ..< 65_550, 100_000 ..< 700_000] {
            let read = try await RemoteFile.waiting { try found.read(range) }
            XCTAssertEqual(read, bytes.subdata(in: Int(range.lowerBound) ..< Int(range.upperBound)))
        }
        // Each once, and a few in one go.
        XCTAssertEqual(sample.now.asked, [0 ... 0, 15 ... 15, 1 ... 1, 2 ... 5, 6 ... 9, 10 ... 10])
        let whole = try await RemoteFile(0, of: copy).whole { _ in }
        XCTAssertEqual(whole, bytes)
        // Its owner stopped sharing it.
        sample.now.shared = [:]
        await assertFails(.gone) { _ = try await RemoteFile.waiting { try found.read(720_000 ..< 800_000) } }
        found.close()
        await assertFails(.letGo) { _ = try await RemoteFile.waiting { try found.read(0 ..< 10) } }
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

    func testYourOwnWaitsWhileItIsOutOffline() async throws {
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
        // Still out, but a clubmate's copy is free: that one is yours to have.
        let anas = UUID()
        sample.now.instead = [dune: (anas, "Ana")]
        copy.claim(.reader)
        let hasAnas = await copy.isReady()
        XCTAssertTrue(hasAnas)
        XCTAssertTrue(sample.now.open.contains(anas))
        XCTAssertNil(library.book(id: book.id)?.borrowedFile)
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

    func testICloudDoesNotAnswerWhenItIsSaved() async throws {
        let id = try borrow().id
        sample.now.allowed = [dune: day(3)]
        try await lending.takeOffline(dune)
        sample.now.trouble = .notAnswering
        await assertFails(.notAnswering) { _ = try await self.places.ready(id) }
        sample.now.trouble = nil
        let shared = sample.now.shared
        let words = folder.appendingPathComponent("words.txt")
        try Data("No book.".utf8).write(to: words)
        sample.now.shared = [dune: [words]]
        await assertFails(.cannotOpen) { _ = try await self.places.ready(id) }
        sample.now.shared = shared
        sample.now.refuses = [dune: .init(isOpen: false, why: .notShared)]
        await assertFails(.letGo) { _ = try await self.places.ready(id) }
    }

    // MARK: Sharing one

    /// A file of your own, big enough for some pieces.
    private func own(_ name: String = "mine.epub", size: Int = 1_000) throws -> LocalBook {
        let id = UUID()
        try Data((0 ..< size).map { UInt8(truncatingIfNeeded: $0 / 3) }).write(to: LibraryStore.booksDirectory.appendingPathComponent(name))
        let book = LocalBook(id: id, fileName: name, title: "Dune", authors: [], identifier: nil, isbn13: nil, coverFileName: nil, addedAt: Date(), bookKey: "mine-\(id)")
        library.add(book)
        sample.now.piece = 100
        return book
    }

    private func kept(_ key: UUID) -> Data { (sample.now.pieces[key] ?? []).reduce(Data(), +) }

    func testSharingPutsACopyInYourICloudFirst() async throws {
        let book = try own(), club = UUID(), id = UUID()
        lending.share(book, as: id, with: club)
        let item = try XCTUnwrap(lending.sharing.first)
        XCTAssertEqual(item.clubId, club)
        try await soon("It never got there.") { self.lending.sharing.isEmpty && !self.lending.mine.lent.isEmpty }
        XCTAssertEqual(lending.mine.lent.map(\.cloudKey), [item.key])
        XCTAssertEqual(kept(item.key), try Data(contentsOf: library.fileURL(for: book)))
        // Another club borrows from the same copy.
        lending.share(book, as: id, with: UUID())
        XCTAssertEqual(lending.sharing.first?.key, item.key)
        try await soon("It never got there.") { self.lending.sharing.isEmpty }
        XCTAssertEqual(sample.now.pieces.count, 1)
    }

    func testItGoesOnFromWhereItWas() async throws {
        let book = try own()
        sample.now.room = 4
        lending.share(book, as: UUID(), with: UUID())
        let item = try XCTUnwrap(lending.sharing.first)
        try await soon("It never said why.") { self.lending.stuck[item.id] == CloudProblem.full.errorDescription }
        XCTAssertEqual(sample.now.pieces[item.key]?.count, 4)
        XCTAssertTrue(sample.now.mine.lent.isEmpty)
        // There is room now, and the app is opened again. Only what was missing goes.
        sample.now.room = 6
        await startAgain()
        try await soon("It never got there.") { self.lending.sharing.isEmpty && !self.lending.mine.lent.isEmpty }
        XCTAssertEqual(sample.now.room, 0)
        XCTAssertEqual(kept(item.key), try Data(contentsOf: library.fileURL(for: book)))
    }

    func testStoppedOnItsWay() async throws {
        sample.now.pace = .milliseconds(30)
        lending.share(try own(), as: UUID(), with: UUID())
        let item = try XCTUnwrap(lending.sharing.first)
        try await soon("It never started.") { self.lending.sent[item.id] ?? 0 > 0 }
        lending.stopSharing(item)
        XCTAssertTrue(lending.sharing.isEmpty)
        try await soon("Its pieces stayed.") { self.sample.now.pieces.isEmpty }
        XCTAssertTrue(sample.now.mine.lent.isEmpty)
    }

    func testAFileThatIsGoneIsNotShared() async throws {
        let book = try own()
        sample.now.isOnline = false
        lending.share(book, as: UUID(), with: UUID())
        library.remove(book)
        try await soon("It stayed.") { self.lending.sharing.isEmpty }
        XCTAssertTrue(sample.now.mine.lent.isEmpty)
    }

    func testStopSharingInSettings() async throws {
        lending.share(try own(), as: UUID(), with: UUID())
        try await soon("It never got there.") { self.lending.sharing.isEmpty && !self.lending.mine.lent.isEmpty }
        await lending.loadShared()
        let book = try XCTUnwrap(lending.shared.first)
        sample.now.isOnline = false
        do { try await lending.stopSharing(book); XCTFail("It said it stopped.") } catch {}
        XCTAssertEqual(lending.shared, [book])
        sample.now.isOnline = true
        try await lending.stopSharing(book)
        XCTAssertTrue(lending.shared.isEmpty)
        try await soon("It stayed in iCloud.") { self.sample.now.pieces.isEmpty }
    }

    func testWhatIsNotSharedAnyMoreLeavesYourICloud() async throws {
        lending.share(try own(), as: UUID(), with: UUID())
        try await soon("It never got there.") { self.lending.sharing.isEmpty && !self.lending.mine.lent.isEmpty }
        let key = try XCTUnwrap(lending.mine.lent.first?.cloudKey)
        // Stopped here a moment ago.
        sample.now.mine.lent = []
        await places.lendingChanged()
        try await soon("It stayed in iCloud.") { self.sample.now.pieces[key] == nil }

        // On the website, while this phone was off. One that is just being made elsewhere stays.
        let old = UUID(), new = UUID()
        sample.now.pieces = [old: [Data([1])], new: [Data([2])]]
        sample.now.since = [old: Date(timeIntervalSinceNow: -2 * 86_400), new: Date()]
        await startAgain()
        try await soon("It stayed in iCloud.") { Set(self.sample.now.pieces.keys) == [new] }

        lending.leaveCloud()
        try await soon("A copy was left behind.") { self.sample.now.pieces.isEmpty }
    }
}
