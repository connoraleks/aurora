import ReaderKit
import XCTest
@testable import Aurora

/// Reader marks kept with the account: what is sent, what is taken in, and which change wins.
/// The database follows the same rules (supabase/tests/annotations.test.ts).
final class AnnotationMergeTests: XCTestCase {
    private let key = "urn:uuid:piranesi"
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func mark(_ id: UUID = UUID(), kind: Annotation.Kind = .highlight, at: Date? = nil, colour: String? = "yellow", note: String? = nil) -> Annotation {
        Annotation(
            id: id, kind: kind, position: Position(index: 1, offset: 40, href: "ch1.xhtml"), length: 12, colour: colour,
            excerpt: "The Beauty of the House", note: note, chapterTitle: "One", createdAt: t0, updatedAt: at ?? t0, bookTitle: "Piranesi"
        )
    }

    private func remote(
        _ id: UUID, at: Date, colour: String? = "yellow", note: String? = nil, removed: Bool = false,
        kind: String = "highlight", book: UUID? = nil, key: String? = nil
    ) -> RemoteAnnotation {
        RemoteAnnotation(
            id: id, bookKey: key ?? self.key, bookId: book, kind: kind, chapterIndex: 1, charOffset: 40, length: 12,
            href: "ch1.xhtml", color: removed ? nil : colour, excerpt: removed ? "" : "The Beauty of the House", note: note,
            chapterTitle: removed ? nil : "One", context: nil, bookTitle: removed ? nil : "Piranesi",
            createdAt: AnnotationTime.string(t0), updatedAt: AnnotationTime.string(at),
            deletedAt: removed ? AnnotationTime.string(at) : nil, syncedAt: "2027-01-15T08:00:00.123456+00:00"
        )
    }

    func testAMarkFromAnotherDeviceIsAdded() {
        var file = AnnotationFile(bookKey: key)
        let id = UUID()
        XCTAssertTrue(AnnotationMerge.apply([remote(id, at: t0, note: "The House")], to: &file))
        XCTAssertEqual(file.annotations.map(\.id), [id])
        XCTAssertEqual(file.annotations.first?.note, "The House")
        XCTAssertEqual(file.annotations.first?.position, Position(index: 1, offset: 40, href: "ch1.xhtml"))
        // It came from the account, so there is nothing to send back.
        XCTAssertTrue(file.unsynced.isEmpty)
        // Rows for other books are not this file's.
        XCTAssertFalse(AnnotationMerge.apply([remote(UUID(), at: t0, key: "urn:uuid:other")], to: &file))
        XCTAssertEqual(file.annotations.count, 1)
    }

    func testTheLatestChangeWins() {
        let id = UUID()
        var file = AnnotationFile(bookKey: key, annotations: [mark(id, at: t0.addingTimeInterval(100))])
        file.unsynced = [id]
        // An older change from another device loses to the one waiting here.
        XCTAssertFalse(AnnotationMerge.apply([remote(id, at: t0.addingTimeInterval(50), colour: "pink")], to: &file))
        XCTAssertEqual(file.annotations.first?.colour, "yellow")
        XCTAssertEqual(file.unsynced, [id])
        // A newer one wins, and the change here is dropped.
        XCTAssertTrue(AnnotationMerge.apply([remote(id, at: t0.addingTimeInterval(200), colour: "pink")], to: &file))
        XCTAssertEqual(file.annotations.first?.colour, "pink")
        XCTAssertTrue(file.unsynced.isEmpty)
    }

    func testTheAccountsCopyOfWhatWasJustSentChangesNothing() {
        let id = UUID()
        var file = AnnotationFile(bookKey: key, annotations: [mark(id)])
        XCTAssertFalse(AnnotationMerge.apply([remote(id, at: t0)], to: &file))
        // The same time but still waiting here (changed again within the second): keep ours.
        file.annotations[0].colour = "green"
        file.unsynced = [id]
        XCTAssertFalse(AnnotationMerge.apply([remote(id, at: t0)], to: &file))
        XCTAssertEqual(file.annotations.first?.colour, "green")
        XCTAssertEqual(file.unsynced, [id])
    }

    func testARemovalElsewhereRemovesItHereUnlessItChangedHereLater() {
        let id = UUID()
        var file = AnnotationFile(bookKey: key, annotations: [mark(id)])
        XCTAssertTrue(AnnotationMerge.apply([remote(id, at: t0.addingTimeInterval(10), removed: true)], to: &file))
        XCTAssertTrue(file.annotations.isEmpty)

        var edited = AnnotationFile(bookKey: key, annotations: [mark(id, at: t0.addingTimeInterval(60), note: "kept")])
        edited.unsynced = [id]
        XCTAssertFalse(AnnotationMerge.apply([remote(id, at: t0.addingTimeInterval(10), removed: true)], to: &edited))
        XCTAssertEqual(edited.annotations.first?.note, "kept")
        // A removed mark this device never had is nothing to add.
        var empty = AnnotationFile(bookKey: key)
        XCTAssertFalse(AnnotationMerge.apply([remote(UUID(), at: t0, removed: true)], to: &empty))
        XCTAssertTrue(empty.annotations.isEmpty)
    }

    func testARemovalWaitingHereHoldsUnlessTheMarkChangedElsewhereLater() {
        let id = UUID()
        var file = AnnotationFile(bookKey: key)
        file.removed = [.init(id: id, at: t0.addingTimeInterval(100))]
        // The account still has the old mark: it stays removed here, and the removal still goes.
        XCTAssertFalse(AnnotationMerge.apply([remote(id, at: t0)], to: &file))
        XCTAssertTrue(file.annotations.isEmpty)
        XCTAssertEqual(file.removed.map(\.id), [id])
        // Changed on another device after it was removed here: it comes back.
        XCTAssertTrue(AnnotationMerge.apply([remote(id, at: t0.addingTimeInterval(200), note: "again")], to: &file))
        XCTAssertEqual(file.annotations.first?.note, "again")
        XCTAssertTrue(file.removed.isEmpty)
        // Already removed on the account too: nothing left to send.
        var both = AnnotationFile(bookKey: key)
        both.removed = [.init(id: id, at: t0)]
        XCTAssertFalse(AnnotationMerge.apply([remote(id, at: t0.addingTimeInterval(5), removed: true)], to: &both))
        XCTAssertTrue(both.removed.isEmpty)
    }

    func testAKindThisVersionDoesntKnowIsLeftOut() {
        var file = AnnotationFile(bookKey: key)
        XCTAssertFalse(AnnotationMerge.apply([remote(UUID(), at: t0, kind: "doodle")], to: &file))
        XCTAssertTrue(file.annotations.isEmpty)
    }

    func testAnotherDeviceSaysWhichCatalogBookTheFileReadsFor() {
        let book = UUID()
        var file = AnnotationFile(bookKey: key)
        AnnotationMerge.apply([remote(UUID(), at: t0, book: book)], to: &file)
        XCTAssertEqual(file.book, book)
        // The account already knows, so there is no link to send.
        XCTAssertFalse(file.hasUnsent)
        // A link made on this device isn't overruled by another device's.
        var linked = AnnotationFile(bookKey: key)
        let mine = UUID()
        linked.book = mine
        AnnotationMerge.apply([remote(UUID(), at: t0, book: book)], to: &linked)
        XCTAssertEqual(linked.book, mine)
        XCTAssertTrue(linked.hasUnsent)
    }

    func testOnlyWhatChangedHereIsSent() {
        let sent = UUID(), waiting = UUID(), book = UUID()
        var file = AnnotationFile(bookKey: key, annotations: [mark(sent), mark(waiting, kind: .bookmark, colour: nil)])
        file.unsynced = [waiting]
        file.book = book
        let rows = AnnotationMerge.rows(for: file)
        XCTAssertEqual(rows.map(\.id), [waiting])
        XCTAssertEqual(rows.first?.bookId, book)
        XCTAssertEqual(rows.first?.kind, "bookmark")
        XCTAssertEqual(rows.first?.updatedAt, AnnotationTime.string(t0))

        AnnotationMerge.markSent(rows, in: &file)
        XCTAssertTrue(file.unsynced.isEmpty)
    }

    func testAMarkChangedAgainWhileItWasBeingSentStillWaits() {
        let id = UUID()
        var file = AnnotationFile(bookKey: key, annotations: [mark(id)])
        file.unsynced = [id]
        let rows = AnnotationMerge.rows(for: file)
        file.annotations[0].updatedAt = t0.addingTimeInterval(1)
        AnnotationMerge.markSent(rows, in: &file)
        XCTAssertEqual(file.unsynced, [id])
    }

    func testRemovalsGoTogetherByWhenTheyWereMade() {
        var file = AnnotationFile(bookKey: key)
        let a = UUID(), b = UUID(), c = UUID()
        file.removed = [.init(id: a, at: t0), .init(id: b, at: t0.addingTimeInterval(9)), .init(id: c, at: t0)]
        let groups = AnnotationMerge.removals(for: file)
        XCTAssertEqual(groups.map(\.at), [t0, t0.addingTimeInterval(9)])
        XCTAssertEqual(Set(groups[0].ids), [a, c])
        XCTAssertEqual(groups[1].ids, [b])
    }

    func testARowCarriesEveryFieldSoABatchHasOneShape() throws {
        let row = AnnotationRow(mark(kind: .bookmark, colour: nil), bookKey: key, bookId: nil)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), [
            "id", "book_key", "book_id", "kind", "chapter_index", "char_offset", "length", "href", "color", "excerpt",
            "note", "chapter_title", "context", "book_title", "created_at", "updated_at", "deleted_at",
        ])
        XCTAssertTrue(json["book_id"] is NSNull)
        XCTAssertTrue(json["color"] is NSNull)
        // Sending a mark says it is not removed.
        XCTAssertTrue(json["deleted_at"] is NSNull)
        XCTAssertEqual(json["chapter_index"] as? Int, 1)
    }

    func testARowKeepsToWhatTheAccountTakes() {
        var long = mark()
        long.excerpt = String(repeating: "x", count: 2500)
        long.note = "  "
        long.colour = "#ff0000"
        long.position = Position(index: -1, offset: -5)
        long.chapterTitle = "A\u{0}B"
        let row = AnnotationRow(long, bookKey: key, bookId: nil)
        XCTAssertEqual(row.excerpt.unicodeScalars.count, AnnotationLimits.excerpt)
        XCTAssertNil(row.color)
        XCTAssertNil(row.note)
        XCTAssertEqual(row.chapterIndex, 0)
        XCTAssertEqual(row.charOffset, 0)
        XCTAssertEqual(row.chapterTitle, "AB")
        // The database counts characters as Unicode scalars: a flag is two.
        XCTAssertEqual(AnnotationLimits.clip("🇨🇦🇨🇦", 3).unicodeScalars.count, 3)
        XCTAssertEqual(AnnotationLimits.colour("pink"), "pink")
        XCTAssertNil(AnnotationLimits.colour("Pink"))
    }

    func testTimesFromTheAccountAreReadWhateverTheirFraction() throws {
        let whole = try XCTUnwrap(AnnotationTime.date("2027-01-15T08:00:00+00:00"))
        XCTAssertEqual(AnnotationTime.date("2027-01-15T08:00:00Z"), whole)
        XCTAssertEqual(try XCTUnwrap(AnnotationTime.date("2027-01-15T08:00:00.5+00:00")).timeIntervalSince(whole), 0.5, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(AnnotationTime.date("2027-01-15T08:00:00.123456+00:00")).timeIntervalSince(whole), 0.123, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(AnnotationTime.date("2027-01-15T08:00:00.123Z")).timeIntervalSince(whole), 0.123, accuracy: 0.0001)
        XCTAssertNil(AnnotationTime.date("yesterday"))
        XCTAssertEqual(AnnotationTime.date(AnnotationTime.string(whole)), whole)
    }

    func testAChangeIsStampedAfterTheOneItReplaces() {
        let now = Date(timeIntervalSince1970: 1_800_000_000.7)
        XCTAssertEqual(AnnotationTime.stamp(now: now), t0)
        XCTAssertEqual(AnnotationTime.stamp(after: t0.addingTimeInterval(-60), now: now), t0)
        // The same second, or a clock elsewhere that runs ahead: one second past it.
        XCTAssertEqual(AnnotationTime.stamp(after: t0, now: now), t0.addingTimeInterval(1))
        XCTAssertEqual(AnnotationTime.stamp(after: t0.addingTimeInterval(3600.4), now: now), t0.addingTimeInterval(3601))
    }

    func testAnOlderFileIsAllStillToSend() throws {
        let id = UUID()
        let old = """
        {"version":1,"bookKey":"\(key)","annotations":[{"id":"\(id.uuidString)","kind":"bookmark","position":{"index":2,"offset":40},
        "length":0,"excerpt":"It was a dark","createdAt":"2027-01-15T08:00:00Z","updatedAt":"2027-01-15T08:00:00Z"}]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(AnnotationFile.self, from: Data(old.utf8))
        XCTAssertEqual(file.unsynced, [id])
        XCTAssertNil(file.owner)
        XCTAssertTrue(file.hasUnsent)
        // Saved again, it remembers what has and hasn't gone.
        var sent = file
        sent.unsynced = []
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let again = try decoder.decode(AnnotationFile.self, from: encoder.encode(sent))
        XCTAssertTrue(again.unsynced.isEmpty)
        XCTAssertEqual(again, sent)
    }

    func testWordsForYourHighlights() {
        func row(_ note: String?) -> BookMark {
            BookMark(id: UUID(), kind: "highlight", excerpt: "A line", note: note, color: nil, chapterTitle: nil, chapterIndex: 0, updatedAt: "2027-01-15T08:00:00Z")
        }
        // Same cases as src/domain/marks.test.ts.
        XCTAssertEqual(BookMarksCopy.summary([row(nil), row(nil)]), "2")
        XCTAssertEqual(BookMarksCopy.summary([row("one"), row(nil)]), "2 · 1 note")
        XCTAssertEqual(BookMarksCopy.summary([row("one"), row("two"), row(nil)]), "3 · 2 notes")
        XCTAssertEqual(BookMarksCopy.cleanNote("  the House\r\nagain  "), "the House\nagain")
        XCTAssertNil(BookMarksCopy.cleanNote("   \n "))
        XCTAssertEqual(
            BookMarksCopy.shareText(excerpt: "The Beauty of the House is immeasurable", note: nil, title: "Piranesi", authors: ["Susanna Clarke"]),
            "\u{201C}The Beauty of the House is immeasurable\u{201D}\nPiranesi, Susanna Clarke"
        )
        XCTAssertEqual(BookMarksCopy.shareText(excerpt: "A line", note: "Mine", title: "Untitled", authors: []), "\u{201C}A line\u{201D}\nMine\nUntitled")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(BookMarksCopy.nextChangeTime(after: "2020-01-01T00:00:00Z", now: now), AnnotationTime.string(now))
        XCTAssertEqual(BookMarksCopy.nextChangeTime(after: nil, now: now), AnnotationTime.string(now))
        // Past a clock that runs ahead: at or just after the last change, never before it.
        let ahead = now.addingTimeInterval(3600)
        let bumped = AnnotationTime.date(BookMarksCopy.nextChangeTime(after: AnnotationTime.string(ahead), now: now)) ?? now
        XCTAssertGreaterThanOrEqual(bumped, ahead)
        XCTAssertLessThan(bumped.timeIntervalSince(ahead), 0.01)
    }
}

/// The book's file on the device: it remembers what changed here until it has been sent.
@MainActor
final class AnnotationStoreSyncTests: XCTestCase {
    private var directory: URL!
    private let user = UUID()

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func highlight(_ offset: Int = 0) -> Annotation {
        let now = Date()
        return Annotation(
            id: UUID(), kind: .highlight, position: Position(index: 1, offset: offset), length: 10, colour: "yellow",
            excerpt: "some words", note: nil, chapterTitle: "One", createdAt: now, updatedAt: now
        )
    }

    private func reopened() -> AnnotationStore { AnnotationStore(bookKey: "k", directory: directory) }

    func testWhatChangesHereWaitsToBeSentAcrossLaunches() {
        let store = reopened()
        let a = highlight(), b = highlight(20)
        store.add(a)
        store.add(b)
        XCTAssertEqual(Set(reopened().pendingRows().map(\.id)), [a.id, b.id])

        store.claim(for: user)
        store.markSent(store.pendingRows())
        XCTAssertFalse(reopened().hasUnsent)
        XCTAssertEqual(reopened().owner, user)

        store.update(id: a.id) { $0.note = "mine" }
        let waiting = reopened().pendingRows()
        XCTAssertEqual(waiting.map(\.id), [a.id])
        XCTAssertEqual(waiting.first?.note, "mine")
    }

    func testAChangeIsStampedLaterThanTheOneBefore() throws {
        let store = reopened()
        let a = highlight()
        store.add(a)
        let first = try XCTUnwrap(store.annotations.first?.updatedAt)
        store.update(id: a.id) { $0.colour = "pink" }
        XCTAssertGreaterThan(try XCTUnwrap(store.annotations.first?.updatedAt), first)
        // Whole seconds: what the file keeps is what was sent.
        XCTAssertEqual(reopened().annotations.first?.updatedAt, store.annotations.first?.updatedAt)
    }

    func testRemovingTellsTheAccountOnlyOnceTheFileIsKeptWithOne() {
        let store = reopened()
        let never = highlight()
        store.add(never)
        store.remove(ids: [never.id])
        // Never synced: the account has nothing to be told.
        XCTAssertFalse(reopened().hasUnsent)

        let a = highlight(), b = highlight(30)
        store.add(a)
        store.add(b)
        store.claim(for: user)
        store.markSent(store.pendingRows())
        store.remove(ids: [a.id, b.id])
        let groups = reopened().pendingRemovals()
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0].ids), [a.id, b.id])
        store.markRemovalsSent(groups[0].ids)
        XCTAssertFalse(reopened().hasUnsent)
    }

    func testMergingHighlightsRemovesTheOldOnesAndSendsTheNew() {
        let store = reopened()
        let a = highlight(), b = highlight(20)
        store.add(a)
        store.add(b)
        store.claim(for: user)
        store.markSent(store.pendingRows())
        let whole = highlight()
        store.replace(ids: [a.id, b.id], with: whole)
        XCTAssertEqual(reopened().pendingRows().map(\.id), [whole.id])
        XCTAssertEqual(Set(reopened().pendingRemovals().flatMap(\.ids)), [a.id, b.id])
    }

    func testAFileIsKeptWithOneAccount() {
        let store = reopened()
        XCTAssertTrue(store.claim(for: user))
        XCTAssertTrue(store.claim(for: user))
        XCTAssertFalse(store.claim(for: UUID()))
        XCTAssertEqual(reopened().owner, user)
    }

    func testTheLinkedBookGoesWithTheRowsAndIsSentOnce() {
        let store = reopened()
        let book = UUID()
        store.add(highlight())
        store.noteBook(nil)
        XCTAssertNil(store.bookToLink)
        store.noteBook(book)
        XCTAssertEqual(store.pendingRows().first?.bookId, book)
        XCTAssertEqual(reopened().bookToLink, book)
        store.markLinked(book)
        XCTAssertNil(reopened().bookToLink)
        // Unlinking here doesn't take the highlights off the book's page.
        store.noteBook(nil)
        XCTAssertNil(store.bookToLink)
        XCTAssertEqual(store.pendingRows().first?.bookId, book)
    }

    func testChangesFromAnotherDeviceAreTakenInAndThePageIsTold() {
        let store = reopened()
        var told = 0
        store.onRemoteChange = { told += 1 }
        let id = UUID()
        let row = RemoteAnnotation(
            id: id, bookKey: "k", bookId: nil, kind: "highlight", chapterIndex: 2, charOffset: 5, length: 9, href: nil,
            color: "blue", excerpt: "from the iPad", note: nil, chapterTitle: "Two", context: nil, bookTitle: nil,
            createdAt: "2027-01-15T08:00:00Z", updatedAt: "2027-01-15T08:00:00Z", deletedAt: nil, syncedAt: "2027-01-15T08:00:01.5+00:00"
        )
        store.merge([row])
        XCTAssertEqual(told, 1)
        XCTAssertEqual(reopened().highlights.map(\.id), [id])
        XCTAssertFalse(reopened().hasUnsent)
        // The same rows again change nothing.
        store.merge([row])
        XCTAssertEqual(told, 1)
    }

    func testSavedWordsAreFoundAndRemovedAcrossBooks() {
        let store = reopened()
        store.claim(for: user)
        let now = Date()
        let word = Annotation(
            id: UUID(), kind: .word, position: Position(index: 0, offset: 3), length: 9, colour: nil, excerpt: "vestibule",
            note: nil, chapterTitle: nil, createdAt: now, updatedAt: now, context: "The First Vestibule.", bookTitle: "Piranesi"
        )
        store.add(word)
        store.markSent(store.pendingRows())
        XCTAssertEqual(AnnotationStore.allWords(directory: directory).map(\.excerpt), ["vestibule"])
        AnnotationStore.removeWord(id: word.id, directory: directory)
        XCTAssertTrue(AnnotationStore.allWords(directory: directory).isEmpty)
        // The account is told, so the word goes from the reader's other devices too.
        XCTAssertEqual(reopened().pendingRemovals().flatMap(\.ids), [word.id])
    }
}
