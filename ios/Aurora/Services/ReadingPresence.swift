import UIKit

/// Tells friends "reading now" (the green ring on your picture) while a book is read or heard:
/// the book and comic readers, the audiobook player, and Listening once its page is left. The
/// service forgets it five minutes after the last time it was told, so it is told every couple
/// of minutes, and at once when reading ends.
@MainActor
final class ReadingPresence {
    /// The book on the shelf. Nil for a file that isn't tied to one, which nobody hears about.
    private let book: () -> UUID?
    private let now: () -> Date
    private let tell: (UUID?) -> Void
    private var lastTold = Date.distantPast

    init(book: @escaping () -> UUID?, now: @escaping () -> Date = Date.init, tell: @escaping (UUID?) -> Void) {
        self.book = book
        self.now = now
        self.tell = tell
    }

    convenience init(api: AuroraAPI?, book: @escaping () -> UUID?) {
        self.init(book: book, tell: { id in
            guard let api else { return }
            Task { try? await api.setReadingNow(bookId: id) }
        })
    }

    func ping() {
        guard let id = book() else { return }
        lastTold = now()
        tell(id)
    }

    /// For something that goes on without a page to keep it: asked often, told every couple of minutes.
    func pingIfDue() {
        if now().timeIntervalSince(lastTold) >= ReadingNow.heartbeatSeconds { ping() }
    }

    func end() {
        guard book() != nil else { return }
        lastTold = .distantPast
        tell(nil)
    }

    /// While a reader is on screen. Ends when its view goes away.
    func keep() async {
        guard book() != nil else { return }
        while !Task.isCancelled {
            if UIApplication.shared.applicationState == .active { ping() }
            try? await Task.sleep(for: .seconds(ReadingNow.heartbeatSeconds))
        }
    }
}
