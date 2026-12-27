import XCTest
@testable import Aurora

/// The rules every place follows, and what the app makes of an Audiobookshelf server's answers.
final class PlaceRulesTests: XCTestCase {
    private let server = PlaceKey(kind: .homeServer, id: UUID())

    private func entry(_ title: String, by author: String = "Mara Ellison", subtitle: String? = nil, isbn: String? = nil) throws -> ShelfEntry {
        var book: [String: Any] = ["id": UUID().uuidString, "title": title, "authors": [author]]
        book["subtitle"] = subtitle
        book["isbn13"] = isbn
        let row: [String: Any] = [
            "id": UUID().uuidString, "book_id": book["id"]!, "status": "want_to_read", "progress_percent": 0,
            "review_has_spoilers": false, "moods": [String](), "spoiler_shield": true, "updated_at": "2026-12-24T09:00:00Z", "book": book,
        ]
        return try JSONDecoder().decode(ShelfEntry.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func book(_ title: String, by author: String = "Mara Ellison", _ format: PlaceBook.Format = .audiobook, id: String = UUID().uuidString) -> PlaceBook {
        PlaceBook(id: server.ref(id), title: title, authors: [author], format: format, seconds: format == .audiobook ? 3600 : nil, isCataloged: true)
    }

    // MARK: Where a book is

    func testAPlaceIsReadBackFromABook() throws {
        for kind in PlaceKind.allCases {
            let key = PlaceKey(kind: kind, id: UUID())
            let found = try XCTUnwrap(PlaceKey.parse(key.ref("Comics/Saga 012.cbz")))
            XCTAssertEqual(found.key, key)
            XCTAssertEqual(found.inside, "Comics/Saga 012.cbz")
        }
        // As linked folders wrote it before there were other places.
        let id = UUID()
        XCTAssertEqual(PlaceKey(kind: .folder, id: id).ref("a.epub"), "\(id.uuidString)/a.epub")
        XCTAssertNil(PlaceKey.parse("nonsense"))
        XCTAssertNil(PlaceKey.parse("moon:\(id.uuidString)/a.epub"))
    }

    func testOnlyAPlaceThatKeepsItsBooksIsAHome() {
        var file = LocalBook(away: book("The Lantern Keeper"))
        XCTAssertTrue(file.isAway)
        XCTAssertTrue(file.isAudio)
        XCTAssertEqual(file.audio?.totalSeconds, 3600)
        XCTAssertEqual(file.home, server)
        XCTAssertTrue(file.isOffer)
        file.sourceKey = PlaceKey(kind: .folder, id: UUID()).ref("a.epub")
        XCTAssertNil(file.home)
    }

    // MARK: Joining the books you track

    func testBooksYouTrackFindTheirFile() throws {
        let entries = [try entry("The Lantern Keeper", subtitle: "A Novel"), try entry("Hollow Pines", by: "June Aldous")]
        let audio = book("The Lantern Keeper: A Novel"), text = book("The Lantern Keeper", .ebook), other = book("Winter Rooms", by: "Hana Voss")
        let joins = PlaceShelf.joins([audio, text, other], entries: entries, library: [], declined: [])
        XCTAssertEqual(joins, [.init(book: audio, entryId: entries[0].id), .init(book: text, entryId: entries[0].id)])
        // Taken out by the reader, or here already.
        XCTAssertEqual(PlaceShelf.joins([audio], entries: entries, library: [], declined: [audio.id]), [])
        XCTAssertEqual(PlaceShelf.joins([audio], entries: entries, library: [LocalBook(away: audio)], declined: []), [])
        // The book has an audiobook of its own.
        var own = LocalBook(away: book("The Lantern Keeper", id: "own"))
        own.shelfEntryId = entries[0].id
        XCTAssertEqual(PlaceShelf.joins([audio, text], entries: entries, library: [own], declined: []).map(\.book), [text])
    }

    func testTheSameISBNIsEnough() throws {
        let tracked = try entry("Der Laternenwärter", by: "M. Ellison", isbn: "9780306406157")
        var listed = book("The Lantern Keeper")
        listed.isbn13 = "9780306406157"
        XCTAssertEqual(PlaceShelf.joins([listed], entries: [tracked], library: [], declined: []).map(\.entryId), [tracked.id])
    }

    func testBooksAPlaceNoLongerHasGo() {
        let kept = LocalBook(away: book("A", id: "a")), lost = LocalBook(away: book("B", id: "b"))
        var downloaded = LocalBook(away: book("C", id: "c"))
        downloaded.awaitsDownload = nil
        XCTAssertEqual(PlaceShelf.gone(from: server, listed: [book("A", id: "a")], library: [kept, lost, downloaded]), [lost.id])
    }

    func testCountingAndSearching() {
        XCTAssertEqual(PlaceShelf.count([]), "No books yet")
        XCTAssertEqual(PlaceShelf.count([book("A")]), "1 audiobook")
        XCTAssertEqual(PlaceShelf.count([book("A", .ebook), book("B", .comic)]), "2 ebooks and comics")
        XCTAssertEqual(PlaceShelf.count([book("A"), book("B", .comic)]), "2 books")
        let books = [book("Café Nights", by: "Ana Reyes"), book("Hollow Pines", by: "June Aldous")]
        XCTAssertEqual(PlaceShelf.search(books, for: "cafe reyes").map(\.title), ["Café Nights"])
        XCTAssertEqual(PlaceShelf.search(books, for: " ").count, 2)
        XCTAssertEqual(PlaceShelf.search(books, for: "pines reyes").count, 0)
    }

    // MARK: Addresses

    func testAddressesAsPeopleTypeThem() throws {
        let read: [(String, String)] = [
            ("192.168.1.20:13378", "http://192.168.1.20:13378"), (" nas:13378 ", "http://nas:13378"), ("http://nas.local:13378/", "http://nas.local:13378"),
            ("books.example.com", "https://books.example.com"), ("https://example.com/audiobookshelf/login", "https://example.com/audiobookshelf"),
            ("https://example.com/audiobookshelf/library/abc?x=1#y", "https://example.com/audiobookshelf"), ("HTTPS://Books.example.com", "https://Books.example.com"),
            ("box.tail1234.ts.net:13378", "http://box.tail1234.ts.net:13378"), ("100.101.102.103", "http://100.101.102.103"), ("http://[fd7a::1]:13378", "http://[fd7a::1]:13378"),
        ]
        for (typed, url) in read { XCTAssertEqual(try ServerAddress.url(from: typed).absoluteString, url, typed) }
        for typed in ["http://books.example.com", "http://8.8.8.8:13378", "http://172.32.0.1", "http://100.128.0.1"] {
            XCTAssertThrowsError(try ServerAddress.url(from: typed), typed) { XCTAssertEqual($0 as? ServerAddress.Problem, .needsHTTPS) }
        }
        for typed in ["", "my server", "ftp://nas", "https://", "https://sam:secret@example.com", "https://a..b"] {
            XCTAssertThrowsError(try ServerAddress.url(from: typed), typed) { XCTAssertEqual($0 as? ServerAddress.Problem, .unreadable) }
        }
        XCTAssertEqual(ServerAddress.shown(URL(string: "http://192.168.1.20:13378")!), "192.168.1.20:13378")
        XCTAssertEqual(ServerAddress.shown(URL(string: "https://example.com/audiobookshelf")!), "example.com/audiobookshelf")
    }

    // MARK: Audiobookshelf's answers

    func testAListWithThingsTheAppDoesntKnow() throws {
        let json = """
        {"results":[
          {"id":"a","mediaType":"book","isMissing":false,"media":{"metadata":{"title":"Good Omens","authorName":"Terry Pratchett, Neil Gaiman","narratorName":"Martin Jarvis","isbn":"978-0-306-40615-7"},"numTracks":3,"duration":45000.5,"size":600000000,"ebookFormat":"epub"}},
          {"id":"b","media":{"metadata":{"title":"Saga"},"numTracks":0,"size":90000,"ebookFormat":"cbz"}},
          {"id":"c","media":{"metadata":{"title":"Kindle only"},"numTracks":0,"ebookFormat":"azw3"}},
          {"id":"d","isMissing":true,"media":{"metadata":{"title":"Gone"},"numTracks":1}},
          {"id":"e","media":"nonsense"},
          {"id":"f","media":{"metadata":{"title":null},"numTracks":1}}
        ],"total":6,"somethingNew":{"x":1}}
        """
        let page = try JSONDecoder().decode(Audiobookshelf.Page.self, from: Data(json.utf8))
        XCTAssertEqual(page.results.count, 6)
        let books = page.items.flatMap { Audiobookshelf.books($0, in: server) }
        XCTAssertEqual(books.map(\.inside), ["a/audio", "a/ebook", "b/ebook"])
        XCTAssertEqual(books.map(\.format), [.audiobook, .ebook, .comic])
        XCTAssertEqual(books[0].authors, ["Terry Pratchett", "Neil Gaiman"])
        XCTAssertEqual(books[0].isbn13, "9780306406157")
        XCTAssertEqual(books[0].seconds, 45000.5)
        XCTAssertEqual(books.map(\.size), [600_000_000, 0, 90000])
        XCTAssertEqual(Audiobookshelf.item(books[1])?.id, "a")
        XCTAssertEqual(Audiobookshelf.item(books[1])?.isAudio, false)
    }

    func testOneBooksFilesAndChapters() throws {
        let json = """
        {"id":"a","media":{"tracks":[{"ino":"12","metadata":{"filename":"../../x.MP3","ext":".MP3","size":10}},{"ino":13,"metadata":{"filename":"y.m4b"}}],
         "ebookFile":{"ino":"14","metadata":{"filename":"notes.txt","ext":".txt"}},"chapters":[{"id":0,"start":0,"title":" Opening "},{"id":1,"start":61.5,"title":""},{"id":2}]}}
        """
        let whole = try JSONDecoder().decode(Audiobookshelf.Whole.self, from: Data(json.utf8))
        let tracks = try XCTUnwrap(whole.media.tracks)
        XCTAssertEqual(tracks.map(\.ino), ["12", "13"])
        // Never the server's own name: it becomes a path.
        XCTAssertEqual(tracks.enumerated().map { Audiobookshelf.fileName($1, of: book("A"), number: $0 + 1) }, ["0001.mp3", "0002.m4b"])
        XCTAssertNil(Audiobookshelf.fileName(try XCTUnwrap(whole.media.ebookFile), of: book("A", .ebook), number: 1))
        XCTAssertEqual(whole.chapters.map(\.title), ["Opening", "Chapter 2"])
        XCTAssertEqual(whole.chapters.map(\.start), [0, 61.5])
    }

    func testAnIdCannotLeaveItsPlaceInAnAddress() {
        let base = URL(string: "http://nas:13378/abs")!
        XCTAssertEqual(Audiobookshelf.item(base, "../../logout").url?.path, "/abs/api/items/logout")
        XCTAssertEqual(Audiobookshelf.file(base, item: "li_1-a", file: "99").url?.path, "/abs/api/items/li_1-a/file/99/download")
        XCTAssertEqual(Audiobookshelf.signIn(base, username: "a", password: "b").value(forHTTPHeaderField: "x-return-tokens"), "true")
    }
}
