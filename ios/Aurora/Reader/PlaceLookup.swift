import Foundation
import ReaderKit

/// The account being asked where a book was read last, while the book opens. A quick answer
/// decides the page it opens on; a later one is offered over the open page ("Go to page 212"),
/// so a slow connection never holds the page back.
@MainActor
final class PlaceLookup {
    /// How long opening a book may wait, counted from the question. The file opens meanwhile,
    /// so most of it isn't felt.
    static let patience: Duration = .milliseconds(500)

    private let asked = ContinuousClock.now
    private var work: Task<ReadingPlace?, Never>?
    private var isAnswered = false
    private var waiting: CheckedContinuation<Void, Never>?

    init(_ ask: @escaping @MainActor () async -> ReadingPlace?) {
        work = Task {
            let place = await ask()
            isAnswered = true
            stopWaiting()
            return place
        }
    }

    /// Whether the answer is in, waiting for it no longer than `patience` after the question.
    func answersInTime(_ patience: Duration = PlaceLookup.patience) async -> Bool {
        let left = asked + patience - .now
        guard !isAnswered, left > .zero else { return isAnswered }
        // Not a task group: that waits for the request too, however long it takes.
        let timer = Task {
            try? await Task.sleep(for: left)
            stopWaiting()
        }
        await withCheckedContinuation { waiting = $0 }
        timer.cancel()
        return isAnswered
    }

    /// The account's place for the book, however long that takes. Nil when it has none.
    func place() async -> ReadingPlace? { await work?.value }

    private func stopWaiting() {
        waiting?.resume()
        waiting = nil
    }
}

#if DEBUG
extension PlaceLookup {
    /// `-latePlace 60`: as on a slow connection, the account says a second after the question
    /// that the book was read later on another device, that far in. For looking at the offer.
    static func rehearsal(for book: LocalBook) -> PlaceLookup? {
        let percent = UserDefaults.standard.double(forKey: "latePlace")
        guard percent > 0 else { return nil }
        let page = book.comic.map { ComicLayout.page(atPercent: percent, pageCount: $0.pageCount) }
        return PlaceLookup {
            try? await Task.sleep(for: .seconds(1))
            return ReadingPlace(page: page, percent: percent, readAt: Date())
        }
    }
}
#endif
