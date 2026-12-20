import Foundation
import Supabase

/// Keeps the reader's highlights, notes, bookmarks and saved words in step with their
/// account, so they follow them to another device and survive a lost phone.
///
/// It runs shortly after a mark changes here, when the app comes forward and on sign-in:
/// first it takes in what the account has that this device hasn't seen, then it sends what
/// changed here. The latest change wins (see `AnnotationMerge`). Offline, what's waiting
/// stays in each book's file until the next run. Settings > Reading can turn it off for
/// this device, which then neither sends nor fetches.
@MainActor
final class AnnotationSync {
    static let shared = AnnotationSync()

    /// "Sync highlights and bookmarks" in Settings. On unless the reader turned it off here.
    static let enabledKey = "reader.syncMarks"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private static let page = 500

    private var api: AuroraAPI?
    private var userId: UUID?
    private weak var library: LibraryStore?
    private var current: Task<Void, Never>?
    private var again = false
    private var soon: Task<Void, Never>?

    /// Signed in: sync for this reader from now on, starting with a run.
    func connect(api: AuroraAPI, userId: UUID, library: LibraryStore) {
        self.api = api
        self.userId = userId
        self.library = library
        AnnotationStore.onLocalChange = { [weak self] in self?.changed() }
        Task { await sync() }
    }

    /// Signed out: stop. What's waiting stays in the files for whoever they are kept with.
    func disconnect(userId: UUID) {
        guard self.userId == userId else { return }
        soon?.cancel()
        api = nil
        self.userId = nil
    }

    /// A mark changed here: send it in a moment, so a run of changes goes together.
    func changed() {
        guard api != nil, Self.isEnabled else { return }
        soon?.cancel()
        soon = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    /// One run now: fetch, then send. Returns when it is done. Asked for while a run is
    /// going, it has that run go round once more and returns when that is done.
    func sync() async {
        guard Self.isEnabled, let api, let userId else { return }
        if let current {
            again = true
            await current.value
            return
        }
        let run = Task { [weak self] in
            guard let self else { return }
            await self.run(api, userId)
            self.current = nil
        }
        current = run
        await run.value
    }

    private func run(_ api: AuroraAPI, _ userId: UUID) async {
        repeat {
            again = false
            do {
                try await pull(api, userId)
                try await push(api, userId)
            } catch {
                // Offline, or the account couldn't be reached: what's waiting waits.
                return
            }
        } while again
    }

    private func cursorKey(_ userId: UUID) -> String { "annotations.cursor.\(userId.uuidString)" }

    /// Takes in what the account took since this device last asked, a page at a time.
    private func pull(_ api: AuroraAPI, _ userId: UUID) async throws {
        var since = UserDefaults.standard.string(forKey: cursorKey(userId))
        var after: UUID?
        while true {
            let rows = try await api.annotationsSince(since, after: after, limit: Self.page)
            guard let last = rows.last, self.userId == userId else { return }
            for (bookKey, group) in Dictionary(grouping: rows, by: \.bookKey) {
                let store = AnnotationStore.open(bookKey: bookKey)
                guard store.claim(for: userId) else { continue }
                store.merge(group)
            }
            since = last.syncedAt
            after = last.id
            UserDefaults.standard.set(since, forKey: cursorKey(userId))
            if rows.count < Self.page { return }
        }
    }

    /// Sends what changed here: new and changed marks, removals, and which catalog book a
    /// file's marks belong to.
    private func push(_ api: AuroraAPI, _ userId: UUID) async throws {
        let links = localLinks()
        let waiting = AnnotationStore.files().filter { file in
            guard file.owner == nil || file.owner == userId else { return false }
            if let linked = links[file.bookKey], linked != file.book { return true }
            return file.hasUnsent
        }
        for file in waiting {
            guard self.userId == userId else { return }
            let store = AnnotationStore.open(bookKey: file.bookKey)
            store.noteBook(links[file.bookKey])
            guard store.hasUnsent, store.claim(for: userId) else { continue }
            do {
                for rows in store.pendingRows().chunked(AnnotationLimits.batch) {
                    try await api.pushAnnotations(rows)
                    store.markSent(rows)
                }
                for removal in store.pendingRemovals() {
                    // Ids travel in the address, so fewer at a time.
                    for ids in removal.ids.chunked(100) {
                        try await api.removeAnnotations(ids: ids, at: removal.at)
                        store.markRemovalsSent(ids)
                    }
                }
                if let book = store.bookToLink {
                    try await api.linkAnnotations(bookKey: store.bookKey, bookId: book)
                    store.markLinked(book)
                }
            } catch is PostgrestError {
                // The account turned this book's marks down (a limit, say). The other books
                // still go; this one is tried again next time.
                continue
            }
        }
    }

    /// Which catalog book each book file on this device is linked to in the library.
    private func localLinks() -> [String: UUID] {
        var links: [String: UUID] = [:]
        for book in library?.books ?? [] where !book.isAudio && !book.isComic {
            guard let key = book.bookKey, let linked = book.auroraBookId, links[key] == nil else { continue }
            links[key] = linked
        }
        return links
    }
}

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return [] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0 ..< Swift.min($0 + size, count)]) }
    }
}
