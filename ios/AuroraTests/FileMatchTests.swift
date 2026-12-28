import XCTest
@testable import Aurora

/// Which book a file is: strict when the app decides by itself, loose when the reader chose.
final class FileMatchTests: XCTestCase {
    private func entry(_ title: String, by authors: [String] = ["Brandon Sanderson"], subtitle: String? = nil, isbn: String? = nil,
                       status: String = "want_to_read", percent: Double = 0, comic: String? = nil,
                       cover: String? = nil, ownCover: String? = nil) throws -> ShelfEntry {
        var book: [String: Any] = ["id": UUID().uuidString, "title": title, "authors": authors]
        book["subtitle"] = subtitle
        book["isbn13"] = isbn
        book["comic_kind"] = comic
        book["cover_url"] = cover
        var row: [String: Any] = [
            "id": UUID().uuidString, "book_id": book["id"]!, "status": status, "progress_percent": percent,
            "review_has_spoilers": false, "moods": [String](), "spoiler_shield": true,
            "updated_at": "2026-12-24T09:00:00Z", "book": book,
        ]
        row["cover_url"] = ownCover
        return try JSONDecoder().decode(ShelfEntry.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func file(_ title: String, by authors: [String] = ["Brandon Sanderson"], isbn: String? = nil, audio: Bool = false) -> LocalBook {
        var book = LocalBook(id: UUID(), fileName: "x.epub", title: title, authors: authors, isbn13: isbn, addedAt: Date(timeIntervalSince1970: 0))
        if audio { book.audio = LocalAudio(tracks: [AudioTrack(fileName: "0001.m4b", seconds: 36000)], chapters: []) }
        return book
    }

    // MARK: Titles

    func testTheSameBookUnderAnotherEditionsName() {
        XCTAssertTrue(FileMatch.sameTitle("Project Hail Mary: A Novel", "Project Hail Mary"))
        XCTAssertTrue(FileMatch.sameTitle("Dune (Movie Tie-In)", "Dune"))
        XCTAssertTrue(FileMatch.sameTitle("Dune: Deluxe Edition", "Dune"))
        XCTAssertTrue(FileMatch.sameTitle("The Way of Kings (The Stormlight Archive, Book 1)", "Way of Kings"))
        XCTAssertTrue(FileMatch.sameTitle("The Way of Kings (Stormlight Archive #1) [Unabridged]", "The Way of Kings"))
        XCTAssertTrue(FileMatch.sameTitle("Pride & Prejudice", "Pride and Prejudice"))
    }

    func testBooksOfASeriesStayApart() {
        XCTAssertFalse(FileMatch.sameTitle("Mistborn: The Final Empire", "Mistborn: The Well of Ascension"))
        XCTAssertFalse(FileMatch.sameTitle("Mistborn", "Mistborn: The Well of Ascension"))
        XCTAssertFalse(FileMatch.sameTitle("Saga (Volume 1)", "Saga (Volume 2)"))
        XCTAssertFalse(FileMatch.sameTitle("The Gathering (Shadow Falls, Book 1)", "The Gathering (Shadow Falls, Book 2)"))
        XCTAssertFalse(FileMatch.sameTitle("Dune Messiah", "Dune"))
        XCTAssertFalse(FileMatch.sameTitle("", ""))
    }

    func testAuthorNamesEitherWayRound() {
        XCTAssertTrue(FileMatch.sharesAuthor(["Sanderson, Brandon"], ["Brandon Sanderson"]))
        XCTAssertTrue(FileMatch.sharesAuthor(["Neil Gaiman & Terry Pratchett"], ["Terry Pratchett"]))
        XCTAssertTrue(FileMatch.sharesAuthor(["Le Guin, Ursula K."], ["Ursula K. Le Guin"]))
        XCTAssertFalse(FileMatch.sharesAuthor(["Frank Herbert"], ["Brandon Sanderson"]))
        XCTAssertFalse(FileMatch.sharesAuthor([], []))
    }

    // MARK: Deciding by itself

    func testAFileGoesToTheBookYouTrack() throws {
        let tracked = try entry("The Way of Kings", status: "reading")
        let shelf = [try entry("Words of Radiance"), tracked]
        XCTAssertEqual(FileMatch.entry(for: file("The Way of Kings"), in: shelf, taken: [])?.id, tracked.id)
        XCTAssertNil(FileMatch.entry(for: file("Oathbringer"), in: shelf, taken: []))
        XCTAssertNil(FileMatch.entry(for: file("The Way of Kings", by: ["Someone Else"]), in: shelf, taken: []))
    }

    func testTheISBNIsEnough() throws {
        let tracked = try entry("El imperio final", by: ["B. Sanderson"], isbn: "9780765311788")
        XCTAssertEqual(FileMatch.entry(for: file("Mistborn", by: [], isbn: "9780765311788"), in: [tracked], taken: [])?.id, tracked.id)
    }

    func testTheCatalogsSubtitleCounts() throws {
        let tracked = try entry("Sapiens", by: ["Yuval Noah Harari"], subtitle: "A Brief History of Humankind")
        XCTAssertEqual(FileMatch.entry(for: file("Sapiens: A Brief History of Humankind", by: ["Harari, Yuval Noah"]), in: [tracked], taken: [])?.id, tracked.id)
    }

    func testTwoCopiesAskUnlessOneIsBeingRead() throws {
        let done = try entry("Dune", by: ["Frank Herbert"], status: "finished")
        let waiting = try entry("Dune", by: ["Frank Herbert"])
        let reading = try entry("Dune", by: ["Frank Herbert"], status: "reading")
        let dune = file("Dune", by: ["Frank Herbert"])
        XCTAssertNil(FileMatch.entry(for: dune, in: [done, waiting], taken: []))
        XCTAssertEqual(FileMatch.entry(for: dune, in: [done, reading, waiting], taken: [])?.id, reading.id)
    }

    func testABookThatHasItsFileAndComicsAreLeftAlone() throws {
        let tracked = try entry("Dune", by: ["Frank Herbert"])
        XCTAssertNil(FileMatch.entry(for: file("Dune", by: ["Frank Herbert"]), in: [tracked], taken: [tracked.id]))
        var comic = file("Dune", by: ["Frank Herbert"])
        comic.comic = LocalComic(pageCount: 20, format: "zip")
        XCTAssertNil(FileMatch.entry(for: comic, in: [tracked], taken: []))
        // The novel's file isn't the graphic novel.
        XCTAssertNil(FileMatch.entry(for: file("Dune", by: ["Frank Herbert"]), in: [try entry("Dune", by: ["Frank Herbert"], comic: "graphic_novel")], taken: []))
    }

    // MARK: A file you chose

    func testAskingWhenTheFileSeemsToBeAnotherBook() {
        XCTAssertTrue(FileMatch.looksLike(file("The Final Empire"), title: "Mistborn: The Final Empire"))
        XCTAssertTrue(FileMatch.looksLike(file("Sapiens: A Brief History of Humankind"), title: "Sapiens"))
        XCTAssertTrue(FileMatch.looksLike(file("Duna", isbn: "9780441172719"), title: "Dune", isbn13: "9780441172719"))
        XCTAssertFalse(FileMatch.looksLike(file("Harry Potter and the Goblet of Fire"), title: "Harry Potter and the Chamber of Secrets"))
        XCTAssertFalse(FileMatch.looksLike(file("Oathbringer"), title: "The Way of Kings"))
    }

    func testWhatHappensToAPickedFile() throws {
        let tracked = try entry("Dune", by: ["Frank Herbert"])
        let other = try entry("Emma", by: ["Jane Austen"])
        var dune = file("Dune", by: ["Frank Herbert"])
        XCTAssertEqual(OwnFileModel.outcome(for: dune, entry: tracked, entries: [tracked, other], taken: []), .link)
        XCTAssertEqual(OwnFileModel.outcome(for: dune, entry: other, entries: [tracked, other], taken: []), .doubtful)
        XCTAssertEqual(OwnFileModel.outcome(for: dune, entry: tracked, entries: [tracked, other], taken: [tracked.id]), .slotTaken)
        dune.shelfEntryId = tracked.id
        XCTAssertEqual(OwnFileModel.outcome(for: dune, entry: tracked, entries: [tracked, other], taken: []), .alreadyHere)
        dune.shelfEntryId = other.id
        XCTAssertEqual(OwnFileModel.outcome(for: dune, entry: tracked, entries: [tracked, other], taken: []), .linkedElsewhere)
        // Its book was removed from the library since: free to use.
        dune.shelfEntryId = UUID()
        XCTAssertEqual(OwnFileModel.outcome(for: dune, entry: tracked, entries: [tracked, other], taken: []), .link)
    }

    func testFilesAlreadyOnThePhoneAreOffered() throws {
        let tracked = try entry("Dune", by: ["Frank Herbert"])
        let epub = file("Dune: Deluxe Edition", by: ["Herbert, Frank"])
        let audio = file("Dune", by: ["Frank Herbert"], audio: true)
        XCTAssertEqual(FileMatch.unlinked(for: tracked, in: [epub, audio, file("Emma", by: ["Jane Austen"])]).map(\.id), [epub.id, audio.id])
        // With the ebook there already, only the audiobook is.
        var linked = file("Dune", by: ["Frank Herbert"])
        linked.shelfEntryId = tracked.id
        XCTAssertEqual(FileMatch.unlinked(for: tracked, in: [linked, epub, audio]).map(\.id), [audio.id])
    }

    // MARK: The reader's own file is never deleted

    func testOnlyTheAppsOwnInboxCopiesAreCleared() {
        let home = URL(fileURLWithPath: "/var/mobile/Containers/Data/Application/ABC")
        func cleared(_ path: String) -> Bool { BookImporter.isInboxCopy(URL(fileURLWithPath: path), home: home) }
        XCTAssertTrue(cleared("/var/mobile/Containers/Data/Application/ABC/Documents/Inbox/Dune.epub"))
        XCTAssertTrue(cleared("/var/mobile/Containers/Data/Application/ABC/tmp/com.connoraleks.aurora-Inbox/Dune.epub"))
        // "Open With" in Files hands over the file itself.
        XCTAssertFalse(cleared("/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Documents/Inbox/Dune.epub"))
        XCTAssertFalse(cleared("/var/mobile/Containers/Shared/AppGroup/X/File Provider Storage/Downloads/Dune.epub"))
        XCTAssertFalse(cleared("/var/mobile/Containers/Data/Application/XYZ/Documents/Inbox/Dune.epub"))
        XCTAssertFalse(cleared("/var/mobile/Containers/Data/Application/ABC/Documents/Dune.epub"))
    }

    // MARK: Tying the file to the book

    func testALinkedFileOpensWhereYouAre() throws {
        var dune = file("Dune")
        LibraryStore.tie(&dune, to: try entry("Dune", status: "reading", percent: 42))
        XCTAssertEqual(dune.pendingShelfPercent, 42)
        XCTAssertEqual(dune.lastSyncedPercent, 42)
        XCTAssertTrue(dune.isLinked)
    }

    /// A file added or linked again starts with nothing sent; the first save must not lower the shelf.
    func testAFileLinkedAgainNeverLowersTheShelf() throws {
        var dune = file("Dune")
        dune.percent = 0.18
        LibraryStore.tie(&dune, to: try entry("Dune", status: "reading", percent: 14.77))
        for force in [false, true] {
            XCTAssertFalse(ProgressPolicy().shouldSync(percent: 0.18, lastSyncedPercent: dune.furthestKnownPercent,
                                                       lastSyncedAt: .distantPast, force: force))
        }
    }

    func testAFinishedBooksFileStartsAtTheBeginning() throws {
        var dune = file("Dune")
        LibraryStore.tie(&dune, to: try entry("Dune", status: "finished", percent: 100))
        XCTAssertNil(dune.pendingShelfPercent)
    }

    func testAFileFurtherAlongKeepsItsPlace() throws {
        var dune = file("Dune")
        dune.percent = 60
        LibraryStore.tie(&dune, to: try entry("Dune", status: "reading", percent: 42))
        XCTAssertNil(dune.pendingShelfPercent)
        XCTAssertEqual(dune.percent, 60)
    }

    // MARK: Which cover shows

    /// Connor, 2026-12-28: a book he wanted to read changed its cover when he opened its EPUB.
    func testAddingAFileKeepsTheCoverABookHad() throws {
        let tracked = try entry("Dune", cover: "https://x/standard.jpg")
        var dune = file("Dune")
        LibraryStore.tie(&dune, to: tracked)
        XCTAssertFalse(dune.showsItsCover(for: tracked))
        // Until the reader chooses the file's.
        dune.keepsShelfCover = nil
        XCTAssertTrue(dune.showsItsCover(for: tracked))
    }

    func testAFilesCoverShowsWhenTheBookCameFromItOrHadNone() throws {
        let covered = try entry("Dune", cover: "https://x/standard.jpg"), bare = try entry("Dune")
        var added = file("Dune"), joined = file("Dune")
        LibraryStore.tie(&added, to: covered, isNew: true)
        XCTAssertTrue(added.showsItsCover(for: covered))
        LibraryStore.tie(&joined, to: bare)
        XCTAssertTrue(joined.showsItsCover(for: bare))
    }

    func testAPickOfCoverArtBeatsTheFilesCover() throws {
        let picked = try entry("Dune", cover: "https://x/standard.jpg", ownCover: "https://x/pick.jpg")
        var added = file("Dune"), joined = file("Dune")
        LibraryStore.tie(&added, to: picked, isNew: true)
        LibraryStore.tie(&joined, to: picked)
        XCTAssertFalse(added.showsItsCover(for: picked))
        XCTAssertFalse(joined.showsItsCover(for: picked))
        // Giving the pick up goes back to what each showed before it.
        XCTAssertTrue(added.isDefaultCover(for: picked))
        XCTAssertFalse(joined.isDefaultCover(for: picked))
    }

    /// Files saved by an older version of the app have no say recorded: they look as they did.
    func testAFileFromAnOlderVersionStillShowsItsCover() throws {
        let tracked = try entry("Dune", cover: "https://x/standard.jpg")
        var dune = file("Dune")
        dune.shelfEntryId = tracked.id
        let saved = try JSONDecoder().decode(LocalBook.self, from: JSONEncoder().encode(dune))
        XCTAssertTrue(saved.showsItsCover(for: tracked))
    }
}
