import XCTest
@testable import Aurora

/// How this device's books and the Book Worms folder in iCloud come to agree (`CloudShelf`).
final class CloudShelfTests: XCTestCase {
    private let me = UUID(), someoneElse = UUID()
    private let added = Date(timeIntervalSince1970: 1_800_000_000)

    private func book(_ title: String, key: String? = nil, path: String? = nil) -> LocalBook {
        var book = LocalBook(id: UUID(), fileName: "\(title).epub", title: title, authors: ["Ann Author"], addedAt: added, bookKey: key ?? title)
        book.cloudPath = path
        return book
    }

    private func record(_ book: LocalBook, path: String, size: Int64 = 10, owner: UUID? = nil) -> CloudRecord {
        var kept = book
        kept.cloudPath = path
        return CloudRecord(kept, size: size, owner: owner ?? me)!
    }

    private func plan(_ books: [LocalBook], _ files: [CloudFile], _ records: [CloudRecord] = [], doubles: Set<String> = []) -> CloudShelf.Plan {
        CloudShelf.plan(books: books, files: files, records: Dictionary(uniqueKeysWithValues: records.map { ($0.key, $0) }), reader: me, doubles: doubles)
    }

    func testANewBookGoesUpAndAudiobooksStay() {
        let epub = book("Emma")
        var audio = book("Emma audio")
        audio.audio = LocalAudio(tracks: [], chapters: [])
        XCTAssertEqual(plan([epub, audio], []), CloudShelf.Plan(upload: [epub.id]))
    }

    func testABookAnotherDeviceAlreadySentIsNotSentAgain() {
        let epub = book("Emma")
        let file = CloudFile(path: "Emma.epub", size: 10)
        XCTAssertEqual(plan([epub], [file], [record(epub, path: "Emma.epub")]), CloudShelf.Plan(settle: [epub.id: "Emma.epub"]))
    }

    func testAFileThisDeviceDoesNotHaveArrives() {
        let file = CloudFile(path: "Comics/Saga 001 (2012).cbz", size: 10, isDownloaded: false)
        XCTAssertEqual(plan([], [file]).arrive, [file])
        XCTAssertTrue(plan([], [file], doubles: [file.path]).arrive.isEmpty)
        // Once it's listed, it doesn't arrive again.
        XCTAssertEqual(plan([LocalBook(away: file, record: nil)], [file]), CloudShelf.Plan())
    }

    func testRemovedEverywhereGoesHereToo() {
        let epub = book("Emma", path: "Emma.epub")
        var gone = record(epub, path: "Emma.epub")
        gone.removedAt = added.addingTimeInterval(60)
        XCTAssertEqual(plan([epub], [], [gone]).remove, [epub.id])
        // Its file is still listed: iCloud is only halfway through telling us.
        XCTAssertEqual(plan([epub], [CloudFile(path: "Emma.epub", size: 10)], [gone]), CloudShelf.Plan())
        // Someone else on this iPad removed theirs.
        gone.owner = someoneElse
        XCTAssertTrue(plan([epub], [], [gone]).remove.isEmpty)
    }

    func testAddedAgainAfterRemovingGoesUp() {
        let epub = book("Emma")
        var gone = record(epub, path: "Emma.epub")
        gone.removedAt = added.addingTimeInterval(-60)
        XCTAssertEqual(plan([epub], [], [gone]), CloudShelf.Plan(upload: [epub.id]))
    }

    func testDeletedInTheFilesAppKeepsTheCopyHere() {
        let here = book("Emma", path: "Emma.epub")
        XCTAssertEqual(plan([here], [], [record(here, path: "Emma.epub")]), CloudShelf.Plan())
        var away = book("Persuasion", path: "Persuasion.epub")
        away.awaitsDownload = true
        XCTAssertEqual(plan([away], []).forget, [away.id])
    }

    func testARenamedFileIsFollowed() {
        let epub = book("Emma", path: "Emma.epub")
        let renamed = CloudFile(path: "Austen/Emma (1815).epub", size: 10)
        XCTAssertEqual(plan([epub], [renamed], [record(epub, path: "Emma.epub")]), CloudShelf.Plan(settle: [epub.id: renamed.path]))
        // Two that it could be: neither is taken for it.
        let twin = CloudFile(path: "Other.epub", size: 10)
        XCTAssertTrue(plan([epub], [renamed, twin], [record(epub, path: "Emma.epub")]).settle.isEmpty)
    }

    func testLinksFollowTheirReader() {
        var epub = book("Emma", path: "Emma.epub")
        var kept = record(epub, path: "Emma.epub")
        XCTAssertEqual(CloudShelf.linkChange(epub, record: kept, reader: me), .none)
        let entry = UUID()
        kept.entryId = entry
        XCTAssertEqual(CloudShelf.linkChange(epub, record: kept, reader: me), .follow(entry))
        epub.shelfEntryId = entry
        epub.cloudEntryId = entry
        XCTAssertEqual(CloudShelf.linkChange(epub, record: kept, reader: me), .none)
        epub.shelfEntryId = UUID()
        XCTAssertEqual(CloudShelf.linkChange(epub, record: kept, reader: me), .tell)
        kept.owner = someoneElse
        XCTAssertEqual(CloudShelf.linkChange(epub, record: kept, reader: me), .none)
    }

    func testARecordSaysNothingAboutWhereYouAre() throws {
        var saga = book("Saga 1", path: "Saga 1.cbz")
        saga.comic = LocalComic(pageCount: 44, page: 12, vertical: true, format: "zip", number: "1", bookmarks: [3])
        let kept = try XCTUnwrap(CloudRecord(saga, size: 10, owner: me))
        XCTAssertEqual(kept.comic, LocalComic(pageCount: 44, format: "zip", number: "1"))
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(CloudRecord.self, from: encoder.encode(kept)), kept)
    }

    /// Which cover shows goes with the link, so the book looks the same on every device.
    func testARecordSaysWhetherTheBookKeepsItsCover() {
        var emma = book("Emma", path: "Emma.epub")
        XCTAssertNil(record(emma, path: "Emma.epub").keepsShelfCover)
        emma.keepsShelfCover = true
        XCTAssertEqual(record(emma, path: "Emma.epub").keepsShelfCover, true)
        var own = book("Emma")
        own.takeLink(of: emma)
        XCTAssertEqual(own.keepsShelfCover, true)
    }

    func testADownloadedFileKeepsWhatTheReaderDid() {
        let file = CloudFile(path: "Saga 1.cbz", size: 10)
        var away = LocalBook(away: file, record: nil)
        XCTAssertTrue(away.isAway)
        XCTAssertTrue(away.isComic)
        away.shelfEntryId = UUID()
        away.comic?.page = 9
        var read = book("Saga 1", key: "comic:10-44")
        read.fileName = "x.cbz"
        read.comic = LocalComic(pageCount: 44, format: "zip")
        let link = away.shelfEntryId, id = away.id
        away.arrived(as: read, known: false)
        XCTAssertFalse(away.isAway)
        XCTAssertEqual(away.id, id)
        XCTAssertEqual(away.shelfEntryId, link)
        XCTAssertEqual(away.fileName, "x.cbz")
        XCTAssertEqual(away.bookKey, "comic:10-44")
        XCTAssertEqual(away.comic?.page, 9)
        XCTAssertEqual(away.comic?.pageCount, 44)
    }

    func testFileNames() {
        XCTAssertEqual(CloudShelf.fileName(for: book("Emma: A Novel / 1"), ext: "epub"), "Emma A Novel 1 - Ann Author.epub")
        XCTAssertEqual(CloudShelf.fileName(for: book("..."), ext: "epub"), "- Ann Author.epub")
        XCTAssertLessThan(CloudShelf.fileName(for: book(String(repeating: "é", count: 400)), ext: "epub").utf8.count, 255)
        XCTAssertEqual(CloudShelf.numbered("Emma.epub", 1), "Emma.epub")
        XCTAssertEqual(CloudShelf.numbered("Emma.epub", 2), "Emma 2.epub")
    }
}
