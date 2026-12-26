import Foundation
import UIKit

/// Keeps your exact place in each ebook and comic in step with your account, so a book opens
/// on the page you left on another device (the rules are in `PlaceRules`).
///
/// It fetches on sign-in, when the app comes forward and just before a book opens, and sends a
/// few seconds after you stop turning pages and when you close the book. Offline, a place
/// waits in the library's index until the next send. "Sync my place and highlights" in
/// Settings turns it off for this device, together with `AnnotationSync`.
@MainActor
final class PlaceSync {
    static let shared = PlaceSync()

    private static let userKey = "places.user"

    private var api: AuroraAPI?
    private var userId: UUID?
    private weak var library: LibraryStore?
    private var since: String?
    private var soon: Task<Void, Never>?
    private var sending: Task<Void, Never>?

    /// Signed in: places belong to this reader from now on.
    func connect(api: AuroraAPI, userId: UUID, library: LibraryStore) {
        self.api = api
        self.userId = userId
        self.library = library
        since = nil
        // The files stay on the device when someone else signs in; where the last reader was
        // in them is not theirs to send, or to open at.
        let defaults = UserDefaults.standard
        if let last = defaults.string(forKey: Self.userKey), last != userId.uuidString {
            for book in library.books where book.placeChangedAt != nil || book.otherPlace != nil {
                library.update(book.id) {
                    $0.placeSentAt = $0.placeChangedAt
                    $0.otherPlace = nil
                }
            }
        }
        defaults.set(userId.uuidString, forKey: Self.userKey)
        Task { await sync() }
    }

    func disconnect(userId: UUID) {
        guard self.userId == userId else { return }
        soon?.cancel()
        api = nil
        self.userId = nil
    }

    /// Fetch, then send.
    func sync() async {
        await pull()
        await send()
    }

    /// Files arrived that the account may already have a place for: ask for every place again.
    func filesArrived() {
        since = nil
        Task { await pull() }
    }

    private func pull() async {
        guard AnnotationSync.isEnabled, let api, let library, let userId else { return }
        guard let rows = try? await api.readingPlaces(since: since), self.userId == userId else { return }
        take(rows, in: library)
        since = rows.last?.syncedAt ?? since
    }

    private func take(_ rows: [PlaceRow], in library: LibraryStore) {
        for (id, place) in PlaceRules.arrivals(rows, in: library.books) {
            library.update(id) { $0.otherPlace = place }
        }
    }

    /// Just before a book opens: the account's place for it, unless that takes too long (the
    /// place fetched last is used then).
    func freshen(_ bookId: UUID) async {
        guard AnnotationSync.isEnabled, let api, let library, let userId, let key = library.book(id: bookId)?.bookKey else { return }
        let row: PlaceRow? = await withTaskGroup(of: PlaceRow?.self) { group in
            group.addTask { try? await api.readingPlace(bookKey: key) }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let row, self.userId == userId else { return }
        take([row], in: library)
    }

    /// A page turned: send in a moment, so a run of turns goes as one.
    func changed() {
        guard api != nil, AnnotationSync.isEnabled else { return }
        soon?.cancel()
        soon = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            await self?.send()
        }
    }

    /// The book closed, or the app is going away: send now, and ask iOS for the time to finish.
    func closing() {
        soon?.cancel()
        var pass = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard pass != .invalid else { return }
            UIApplication.shared.endBackgroundTask(pass)
            pass = .invalid
        }
        pass = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
        Task {
            await send()
            end()
        }
    }

    private func send() async {
        // One at a time, and what changed during a send goes with the next.
        if let sending { await sending.value }
        guard AnnotationSync.isEnabled, let api, let library, let userId else { return }
        let waiting = PlaceRules.unsent(in: library.books)
        guard !waiting.isEmpty else { return }
        let run = Task { [weak self] in
            defer { self?.sending = nil }
            for start in stride(from: 0, to: waiting.count, by: 200) {
                let batch = waiting[start ..< min(start + 200, waiting.count)]
                guard self?.userId == userId, (try? await api.saveReadingPlaces(batch.map(\.row))) != nil else { return }
                for sent in batch { library.update(sent.book) { $0.placeSentAt = sent.readAt } }
            }
        }
        sending = run
        await run.value
    }
}
