import XCTest
@testable import Aurora

/// The iCloud library from end to end, with an ordinary folder in iCloud's place.
@MainActor
final class CloudLibraryTests: XCTestCase {
    private let me = UUID()
    private var library: LibraryStore!
    private var files: CloudFiles!
    private var watch: FolderWatch!
    private var cloud: CloudLibrary!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        library = LibraryStore()
        for book in library.books { library.remove(book) }
        files = CloudFiles(root: FileManager.default.temporaryDirectory.appendingPathComponent("cloud-tests-\(UUID().uuidString)", isDirectory: true))
        try files.prepare()
        watch = FolderWatch(files: files)
        defaults = try XCTUnwrap(UserDefaults(suiteName: "cloud-tests"))
        defaults.removePersistentDomain(forName: "cloud-tests")
        startAgain()
    }

    override func tearDown() async throws {
        cloud.disconnect(reader: me)
        for book in library.books { library.remove(book) }
        try? FileManager.default.removeItem(at: files.root)
    }

    /// As when the app starts.
    private func startAgain() {
        cloud?.disconnect(reader: me)
        cloud = CloudLibrary(defaults: defaults)
        cloud.connect(library: library, reader: me, api: nil)
        cloud.start(files: files, watch: watch)
    }

    private func wait(_ what: String, until done: () -> Bool) async {
        let asked = Date()
        for _ in 0 ..< 600 {
            if done() { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        // What each side had, to tell a slow Mac from a wrong rule.
        XCTFail("""
        Never happened: \(what), in \(Int(Date().timeIntervalSince(asked))) seconds. \
        iCloud is \(cloud.availability), on: \(cloud.isOn), lists \(cloud.listing?.books.map(\.path) ?? []). \
        The folder has \(inFolder), removed: \(records().map { $0.removedAt != nil }). \
        Books here: \(library.books.map { "\($0.cloudPath ?? "no path"), away: \($0.isAway)" })
        """)
    }

    private func records() -> [CloudRecord] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: files.records.path)) ?? []
        return files.readRecords(names.map { CloudFile(path: $0, size: 1) }).records
    }

    private var inFolder: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: files.documents.path)) ?? []).sorted() }

    private func addLantern() async throws -> LocalBook {
        switch try await BookImporter.importBook(from: ShowcaseBook.download(), into: library) {
        case .added(let book), .alreadyInLibrary(let book): return book
        }
    }

    /// Adds the sample book, says yes, and waits until it is in the folder with its record.
    private func keepLantern() async throws -> LocalBook {
        let book = try await addLantern()
        cloud.choose(true)
        await wait("the book and its record are in iCloud") { library.book(id: book.id)?.cloudPath != nil && records().count == 1 }
        watch.report()
        await wait("it says so") { cloud.mark(for: library.book(id: book.id)!) == .inCloud }
        return try XCTUnwrap(library.book(id: book.id))
    }

    func testAsksOnceAndNothingMovesBeforeAYes() async throws {
        XCTAssertFalse(cloud.asks, "Nothing to keep yet.")
        _ = try await addLantern()
        XCTAssertTrue(cloud.asks)
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(inFolder, [])
        cloud.choose(false)
        XCTAssertFalse(cloud.asks)
        startAgain()
        XCTAssertFalse(cloud.asks)
    }

    func testTheFolderStaysWhenTheSimulatorSaysWhoIsSignedIn() async throws {
        NotificationCenter.default.post(name: .NSUbiquityIdentityDidChange, object: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(cloud.availability, .ready)
        _ = try await keepLantern()
    }

    func testEachAccountIsAskedForItself() async throws {
        let book = try await keepLantern()
        // Someone else signs in on this device, with the same iCloud.
        cloud.disconnect(reader: me)
        XCTAssertFalse(cloud.isOn)
        let other = UUID()
        cloud.connect(library: library, reader: other, api: nil)
        cloud.start(files: files, watch: watch)
        await wait("they are asked too") { cloud.asks }
        library.update(book.id) { $0.cloudPath = nil }
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertNil(library.book(id: book.id)?.cloudPath, "Nothing goes up before their yes.")
        cloud.choose(false)
        cloud.disconnect(reader: other)

        cloud.connect(library: library, reader: me, api: nil)
        XCTAssertTrue(cloud.isOn, "The first reader's yes still stands.")
    }

    func testAnAnswerFromBeforeAccountsGoesToTheOneSignedIn() {
        defaults.set(false, forKey: "cloud.books")
        startAgain()
        XCTAssertEqual(cloud.choice, false)
        cloud.disconnect(reader: me)
        let other = UUID()
        cloud.connect(library: library, reader: other, api: nil)
        XCTAssertNil(cloud.choice)
        cloud.disconnect(reader: other)
    }

    func testABookGoesUpAndComesBackDown() async throws {
        let book = try await keepLantern()
        XCTAssertEqual(inFolder.count, 1)
        XCTAssertEqual(records().first?.owner, me)
        library.update(book.id) { $0.percent = 42 }

        cloud.removeDownload(book)
        let away = try XCTUnwrap(library.book(id: book.id))
        XCTAssertTrue(away.isAway)
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.fileURL(for: book).path))
        XCTAssertEqual(cloud.mark(for: away), .inCloudOnly)

        let back = try await cloud.download(book.id)
        XCTAssertEqual(back.id, book.id)
        XCTAssertFalse(back.isAway)
        XCTAssertEqual(back.percent, 42)
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.fileURL(for: back).path))
        XCTAssertEqual(library.books.count, 1)
        XCTAssertEqual(inFolder.count, 1)
    }

    func testASecondDeviceGetsTheBookWithoutBeingAsked() async throws {
        let book = try await keepLantern()
        // The other device: the same iCloud and account, an empty library, never asked.
        library.remove(book)
        defaults.removePersistentDomain(forName: "cloud-tests")
        startAgain()
        await wait("the book is listed") { library.books.count == 1 }
        XCTAssertTrue(cloud.isOn)
        let there = try XCTUnwrap(library.books.first)
        XCTAssertTrue(there.isAway)
        XCTAssertEqual(there.title, book.title)
        XCTAssertEqual(there.cloudKey, book.cloudKey)
        let ready = try await cloud.download(there.id)
        XCTAssertEqual(ready.cloudKey, book.cloudKey)
        XCTAssertEqual(library.books.count, 1)
    }

    func testALinkMadeOnAnotherDeviceIsFollowed() async throws {
        let book = try await keepLantern()
        let entry = try XCTUnwrap(ShowcaseFixtures.shelfEntry(ShowcaseFixtures.eLantern))
        var record = try XCTUnwrap(records().first)
        record.entryId = entry.id
        record.bookId = entry.bookId
        try files.write(record)
        watch.report()
        cloud.shelfChanged([entry])
        await wait("linked here too") { library.book(id: book.id)?.shelfEntryId == entry.id }
        // And unlinked here, it is unlinked there.
        library.update(book.id) {
            $0.shelfEntryId = nil
            $0.auroraBookId = nil
        }
        await wait("the record says so") { records().first?.entryId == nil }
    }

    func testRemovedOnAnotherDeviceGoesHere() async throws {
        let book = try await keepLantern()
        var record = try XCTUnwrap(records().first)
        record.removedAt = Date().addingTimeInterval(5)
        try files.write(record)
        try files.remove(XCTUnwrap(book.cloudPath))
        watch.report()
        await wait("gone from here") { library.books.isEmpty }
    }

    /// iCloud can bring the word of a removal first and take the file away later.
    func testRemovedOnAnotherDeviceGoesHereWhenTheFileGoesLast() async throws {
        let book = try await keepLantern()
        var record = try XCTUnwrap(records().first)
        record.removedAt = Date().addingTimeInterval(5)
        try files.write(record)
        watch.report()
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertNotNil(records().first?.removedAt, "The word of the removal stands.")
        try files.remove(XCTUnwrap(book.cloudPath))
        watch.report()
        await wait("gone from here") { library.books.isEmpty }
    }

    func testAddedAgainAfterARemovalStays() async throws {
        let book = try await keepLantern()
        cloud.remove(book, from: library)
        await wait("the record says it was removed") { inFolder.isEmpty && records().first?.removedAt != nil }
        // The record keeps whole seconds.
        try await Task.sleep(for: .seconds(1))
        watch.report()
        let again = try await addLantern()
        await wait("back in iCloud, and the record says so") { inFolder.count == 1 && records().first?.removedAt == nil }
        XCTAssertNotNil(library.book(id: again.id))
    }

    func testARecordThatChangedAtTheSameSizeIsReadAgain() async throws {
        let book = try await keepLantern()
        let entry = try XCTUnwrap(ShowcaseFixtures.shelfEntry(ShowcaseFixtures.eLantern))
        var record = try XCTUnwrap(records().first)
        record.entryId = UUID()
        record.bookId = entry.bookId
        try files.write(record)
        watch.report()
        cloud.shelfChanged([entry])
        // A link to a book this device doesn't have yet waits.
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertNil(library.book(id: book.id)?.shelfEntryId)
        record.entryId = entry.id
        try files.write(record)
        watch.report()
        await wait("linked here too") { library.book(id: book.id)?.shelfEntryId == entry.id }
    }

    func testRemovingTellsTheOtherDevices() async throws {
        let book = try await keepLantern()
        XCTAssertTrue(cloud.removesEverywhere(book))
        cloud.remove(book, from: library)
        XCTAssertTrue(library.books.isEmpty)
        await wait("the file is gone and the record says why") { inFolder.isEmpty && records().first?.removedAt != nil }
        // The folder still lists it for a moment: it must not come back.
        watch.report()
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertTrue(library.books.isEmpty)
    }

    func testDeletedByHandStaysHereUntilAskedBack() async throws {
        let book = try await keepLantern()
        try FileManager.default.removeItem(at: files.url(XCTUnwrap(book.cloudPath)))
        watch.report()
        await wait("only here") { cloud.mark(for: library.book(id: book.id)!) == .onlyHere }
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(inFolder, [])
        XCTAssertFalse(cloud.removesEverywhere(library.book(id: book.id)!))
        cloud.keep(library.book(id: book.id)!)
        await wait("back in the folder") { inFolder.count == 1 }
    }

    func testAFilePutInTheFolderByHandShowsUpAndTurningOffKeepsIt() async throws {
        _ = try await keepLantern()
        try Data([1, 2, 3]).write(to: files.url("Harbor Lights 003 (2024).cbz"))
        watch.report()
        await wait("listed") { library.books.count == 2 }
        cloud.choose(false)
        XCTAssertEqual(library.books.count, 1, "The one that was never downloaded leaves; the other stays.")
        XCTAssertNil(library.books.first?.cloudPath)
        XCTAssertEqual(inFolder.count, 2)
    }

    func testADownloadThatFailsSaysSo() async throws {
        let book = try await keepLantern()
        cloud.removeDownload(book)
        try FileManager.default.removeItem(at: files.url(XCTUnwrap(book.cloudPath)))
        do {
            _ = try await cloud.download(book.id)
            XCTFail("There is no file to download.")
        } catch {
            XCTAssertEqual(cloud.mark(for: library.book(id: book.id)!), .failed)
        }
    }

    func testThePathInsideTheContainer() {
        let container = "iCloud~com~connoraleks~aurora"
        let place = CloudContainerWatch.place(of: "/private/var/mobile/Library/Mobile Documents/\(container)/Documents/Comics/Saga 1.cbz", container: container)
        XCTAssertEqual(place?.area, "Documents")
        XCTAssertEqual(place?.inside, "Comics/Saga 1.cbz")
        XCTAssertNil(CloudContainerWatch.place(of: "/var/mobile/\(container)/Documents", container: container))
    }
}
