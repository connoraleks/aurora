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
    /// The audiobook is playing along with the book right now (Listening, or Follow along).
    var isReadAlong: () -> Bool = { false }
    /// It was at some point since the last send. The place it's sent for may come a moment after
    /// the narration ended, and that stretch was still followed.
    private var followed = false

    private(set) var lastError: Error?

    init(api: AuroraAPI, library: LibraryStore, bookId: UUID) {
        self.api = api
        self.library = library
        self.bookId = bookId
    }

    /// Call after every location change; it decides whether to send.
    func positionChanged(force: Bool = false) {
        if isReadAlong() { followed = true }
        guard let book = library.book(id: bookId), book.shelfEntryId != nil else { return }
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
            positionSeconds: Self.seconds(book), format: Self.format(book)
        )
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
        let readAlong = followed
        followed = false
        inFlight = true
        Task {
            defer { inFlight = false }
            do {
                try await api.logProgress(shelfEntryId: shelfEntryId, percent: percent, chapter: chapter, page: page, positionSeconds: seconds, format: format, readAlong: readAlong)
                lastError = nil
                library.update(bookId) {
                    $0.lastSyncedPercent = percent
                    $0.lastSyncedAt = Date()
                }
                if finishes { FinishMoment.shared.reachedEndInReader() }
            } catch {
                // Goes with the next one.
                if readAlong { followed = true }
                lastError = error
            }
        }
    }
}
