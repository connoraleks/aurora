@testable import Aurora
import ReaderKit
import XCTest

/// Leaving a book while Listening follows the narrator, and coming back to it.
@MainActor
final class ListeningOnTests: XCTestCase {
    private final class Ear: NarrationEar {
        var onEvent: ((NarrationEarEvent) -> Void)?
        var isOn = false
        func start() { isOn = true }
        func stop() { isOn = false }
    }

    private var library: LibraryStore!
    private var sessions: SessionLog!
    private var listeningOn: ListeningOn!
    private var model: ReaderModel!
    private var ear: Ear!
    private var version: String?

    override func setUp() async throws {
        version = UserDefaults.standard.string(forKey: "readAlong.version")
        library = LibraryStore()
        sessions = SessionLog()
        listeningOn = ListeningOn(center: NotificationCenter())
        ear = Ear()
        ShowcaseBook.install(in: library, entryId: ShowcaseFixtures.eLantern, bookId: ShowcaseFixtures.lantern, percent: 0)
        let book = try XCTUnwrap(library.book(id: ShowcaseBook.id))
        model = ReaderModel(book: book, library: library, sessions: sessions, api: nil)
        await model.load()
        guard case let .ready(session) = model.loadState else { return XCTFail("the book didn't open: \(model.loadState)") }
        await session.prepare()
        model.readAlong.setCanListen(true)
        model.readAlong.choose(.listen)
        model.readAlong.book?.makeEar = { [ear] in ear }
        model.positionChanged(Position(index: 0, offset: 0), info: PageInfo(pageInChapter: 0, chapterPageCount: 1, isEstimate: false, isJump: false, chapter: 0))
    }

    override func tearDown() async throws {
        listeningOn.end()
        model.readAlong.stop()
        ShowcaseBook.unlink(in: library, keeping: false)
        UserDefaults.standard.set(version, forKey: "readAlong.version")
    }

    private var saved: LocalBook? { library.book(id: model.bookId) }

    /// The narrator reads this much of the book from `percent` on.
    private func narrate(from percent: Double, characters: Int) async throws {
        guard case let .ready(session) = model.loadState else { return XCTFail("not open") }
        var place = try XCTUnwrap(model.position(atPercent: percent))
        var left = characters
        while left > 0 {
            guard session.document.readingOrder.indices.contains(place.index) else { return }
            let text = await session.content(at: place.index).canonicalText as NSString
            let length = min(left, text.length - place.offset)
            if length > 0 {
                let words = text.substring(with: NSRange(location: place.offset, length: length)).split(whereSeparator: \.isWhitespace)
                for start in stride(from: 0, to: words.count, by: 8) {
                    ear.onEvent?(.heard(words[start ..< min(words.count, start + 8)].joined(separator: " ") + " ", isFinal: true))
                }
            }
            left -= max(length, 0)
            place = Position(index: place.index + 1, offset: 0)
        }
    }

    private func startListening() async throws {
        model.readAlong.start()
        ear.onEvent?(.started)
        for _ in 0 ..< 100 where model.readAlong.phase == .starting { try await Task.sleep(for: .milliseconds(50)) }
        // The book's words are ready once it finds what it hears.
        for _ in 0 ..< 60 where model.readAlong.phase != .running {
            try await narrate(from: 5, characters: 300)
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(model.readAlong.phase, .running)
    }

    func testThePlaceMovesOnAndTheBookOpensAtTheNarrator() async throws {
        try await startListening()
        listeningOn.pageClosed(model)
        XCTAssertTrue(ear.isOn)
        let left = try XCTUnwrap(saved?.percent)
        try await narrate(from: 5, characters: 6000)
        let percent = try XCTUnwrap(saved?.percent)
        XCTAssertGreaterThan(percent, max(left, 5))
        XCTAssertNotNil(saved?.placeChangedAt)

        // Opening the book again gets the same one, at the narrator, still listening.
        let again = try XCTUnwrap(listeningOn.model(for: model.bookId))
        XCTAssertTrue(again === model)
        guard case let .ready(session) = model.loadState else { return XCTFail("not open") }
        let opensAt = try XCTUnwrap(session.progress?.percent(at: try XCTUnwrap(model.initialPosition)))
        XCTAssertGreaterThanOrEqual(opensAt, percent)
        XCTAssertEqual(opensAt, percent, accuracy: 100 * 1200 / Double(try XCTUnwrap(session.progress?.total)))
        listeningOn.pageOpened(model)
        XCTAssertTrue(ear.isOn)
        XCTAssertEqual(model.readAlong.phase, .running)
        XCTAssertFalse(model.readAlong.hasPill)
        XCTAssertNil(listeningOn.model(for: model.bookId), "it's the reader's own again")
    }

    func testAnotherBookEndsIt() async throws {
        try await startListening()
        listeningOn.pageClosed(model)
        listeningOn.willOpen(model.bookId)
        XCTAssertTrue(ear.isOn)
        listeningOn.willOpen(UUID())
        XCTAssertFalse(ear.isOn)
        XCTAssertNil(listeningOn.model(for: model.bookId))
    }

    func testAClosedBookSaysWhyItEnded() async throws {
        try await startListening()
        listeningOn.pageClosed(model)
        ear.onEvent?(.ended("Screen sharing ended."))
        XCTAssertNil(listeningOn.model(for: model.bookId))
        let book = try XCTUnwrap(saved)
        let next = ReaderModel(book: book, library: library, sessions: sessions, api: nil)
        listeningOn.pageOpened(next)
        XCTAssertEqual(next.readAlong.phase, .stopped("Screen sharing ended."))
        // Once.
        next.readAlong.stop()
        listeningOn.pageOpened(next)
        XCTAssertEqual(next.readAlong.phase, .off)
    }

    /// What friends are told: the book, or nil when reading ends.
    private func watchPresence(_ time: @escaping () -> Date = Date.init) -> () -> [UUID?] {
        var told: [UUID?] = []
        model.presence = ReadingPresence(book: { ShowcaseFixtures.lantern }, now: time) { told.append($0) }
        return { told }
    }

    /// The glow's clock asks ten times a second, so it can take a moment.
    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0 ..< 60 where !isDone() { try await Task.sleep(for: .milliseconds(50)) }
    }

    /// Connor, 2027-01-02: every way of reading shows friends the same "reading now". Listening's
    /// went out with the page, though the narrator was still moving the place.
    func testFriendsSeeReadingNowWhileTheNarratorIsHeardWithTheBookClosed() async throws {
        var time = Date()
        let told = watchPresence { time }
        try await startListening()
        XCTAssertEqual(told(), [], "the open page says so itself")
        listeningOn.pageClosed(model)
        try await narrate(from: 5, characters: 600)
        try await wait(until: { !told().isEmpty })
        XCTAssertEqual(told(), [ShowcaseFixtures.lantern])
        try await narrate(from: 6, characters: 600)
        XCTAssertEqual(told().count, 1, "every couple of minutes is enough")
        time += ReadingNow.heartbeatSeconds
        try await narrate(from: 7, characters: 600)
        try await wait(until: { told().count > 1 })
        XCTAssertEqual(told(), [ShowcaseFixtures.lantern, ShowcaseFixtures.lantern])
        ear.onEvent?(.ended("Screen sharing ended."))
        XCTAssertEqual(told(), [ShowcaseFixtures.lantern, ShowcaseFixtures.lantern, nil])
    }

    func testFriendsSeeReadingNowWhileTheNarratorIsHeardInAnotherApp() async throws {
        let told = watchPresence()
        // Off to start the audiobook: nothing is heard yet.
        model.readAlong.appIsAway(true)
        model.flush()
        XCTAssertEqual(told(), [nil])
        try await startListening()
        try await wait(until: { told().count > 1 })
        XCTAssertEqual(told(), [nil, ShowcaseFixtures.lantern])
        // Back in the book and out again, with the narrator reading all along.
        model.readAlong.appIsAway(false)
        model.readAlong.appIsAway(true)
        model.flush()
        XCTAssertEqual(told(), [nil, ShowcaseFixtures.lantern], "it stays on")
        model.readAlong.stop()
        XCTAssertEqual(told(), [nil, ShowcaseFixtures.lantern, nil])
    }

    func testClosingABookWithoutListeningKeepsNothing() {
        listeningOn.pageClosed(model)
        XCTAssertNil(listeningOn.model(for: model.bookId))
    }
}
