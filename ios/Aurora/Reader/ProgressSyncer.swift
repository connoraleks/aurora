import Foundation

/// Sends reading positions for one linked book to Aurora, following `ProgressPolicy`.
/// If a send fails (offline, say) the position stays pending and goes with the next one.
@MainActor
final class ProgressSyncer {
    private let api: AuroraAPI
    private let library: LibraryStore
    private let bookId: UUID
    private let policy = ProgressPolicy()
    private var inFlight = false
    /// The page is following the audiobook right now (Listening, or Follow along).
    var isReadAlong: () -> Bool = { false }
    /// What was read since the last send, by ear and by eye.
    private var stretch = ReadStretch()

    private(set) var lastError: Error?

    init(api: AuroraAPI, library: LibraryStore, bookId: UUID) {
        self.api = api
        self.library = library
        self.bookId = bookId
    }

    /// Call after every location change; it decides whether to send.
    func positionChanged(force: Bool = false) {
        guard let book = library.book(id: bookId), book.shelfEntryId != nil else { return }
        stretch.moved(to: book.percent, from: book.furthestKnownPercent, isFollowing: isReadAlong())
        guard !inFlight else { return }
        guard policy.shouldSync(
            percent: book.percent,
            lastSyncedPercent: book.furthestKnownPercent,
            lastSyncedAt: book.lastSyncedAt,
            force: force
        ) else { return }
        send()
    }

    /// "Set my place here": sends the current page even when it's behind what was synced,
    /// so the reader can move their progress (and spoiler gate) back on purpose.
    func setPlace() async throws {
        guard let book = library.book(id: bookId), let shelfEntryId = book.shelfEntryId else { return }
        let percent = book.percent
        try await api.logProgress(
            shelfEntryId: shelfEntryId, percent: percent, chapter: book.chapter, page: Self.page(book),
            positionSeconds: Self.seconds(book), format: Self.format(book), readAlong: stretch.isListened
        )
        _ = stretch.taken()
        lastError = nil
        library.update(bookId) {
            $0.lastSyncedPercent = percent
            $0.lastSyncedAt = Date()
            $0.lastNotedShelfPercent = percent
        }
    }

    /// Comics send the page too (1-based), so "page 12 of 24" shows on the website.
    private static func page(_ book: LocalBook) -> Int? {
        book.comic.map { $0.page + 1 }
    }

    /// Audiobooks send the time too, so "3h 12m in" shows on the website.
    private static func seconds(_ book: LocalBook) -> Int? {
        book.audio.map { Int($0.position.rounded()) }
    }

    /// Listening is logged as an audiobook, so it counts as listening time, not pages read by eye.
    private static func format(_ book: LocalBook) -> String {
        book.isAudio ? "audiobook" : "ebook"
    }

    private func send() {
        guard let book = library.book(id: bookId), let shelfEntryId = book.shelfEntryId else { return }

        let percent = book.percent
        let chapter = book.chapter
        let page = Self.page(book)
        let seconds = Self.seconds(book)
        let format = Self.format(book)
        // The last page of a book that wasn't at its end before: the finish moment plays once
        // the reader closes. Not for comics (a run of issues would stamp at every one).
        let finishes = percent >= 100 && (book.lastSyncedPercent ?? 0) < 100 && !book.isComic
        let sent = stretch.taken()
        inFlight = true
        Task {
            defer { inFlight = false }
            do {
                try await api.logProgress(shelfEntryId: shelfEntryId, percent: percent, chapter: chapter, page: page, positionSeconds: seconds, format: format, readAlong: sent.isListened)
                lastError = nil
                library.update(bookId) {
                    $0.lastSyncedPercent = percent
                    $0.lastSyncedAt = Date()
                }
                if finishes { FinishMoment.shared.reachedEndInReader() }
            } catch {
                // Goes with the next one.
                stretch.add(sent)
                lastError = error
            }
        }
    }
}

/// How far the book moved on since the last send, split by whether the page was following the
/// audiobook. One entry in the log is one or the other, so the larger part names it.
struct ReadStretch: Equatable {
    private(set) var listened = 0.0
    private(set) var byEye = 0.0
    private var place: Double?

    var isListened: Bool { listened > byEye }

    /// Only new ground counts: `known` is the furthest place already saved.
    mutating func moved(to percent: Double, from known: Double?, isFollowing: Bool) {
        defer { place = percent }
        guard let place else { return }
        let gained = percent - max(place, known ?? 0)
        guard gained > 0 else { return }
        if isFollowing { listened += gained } else { byEye += gained }
    }

    /// Hands over what there is and starts again from the same place.
    mutating func taken() -> ReadStretch {
        defer { (listened, byEye) = (0, 0) }
        return self
    }

    /// A send that failed goes with the next one.
    mutating func add(_ other: ReadStretch) {
        listened += other.listened
        byEye += other.byEye
    }
}
