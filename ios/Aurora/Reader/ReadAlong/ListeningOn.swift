import Foundation
import UIKit

/// Listening that goes on after its book was closed: the reader went to see what a friend is
/// up to, and the narrator kept reading. It keeps the open book (`ReaderModel`) until the
/// reader is back in it, so the place keeps moving and the page opens at the narrator, with
/// nothing to start again. (iOS asks about sharing at every start, so ending it and starting
/// over isn't an option.)
///
/// One book at a time, and opening another one ends it.
@MainActor
final class ListeningOn {
    static let shared = ListeningOn()

    private var model: ReaderModel?
    /// Why it ended while its book was closed, for when that book opens again.
    private var ended: (book: UUID, reason: String)?

    init(center: NotificationCenter = .default) {
        // With the page gone, nothing else saves when the app goes away or looks again when it's back.
        center.addObserver(self, selector: #selector(appLeft), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(appCameBack), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    /// The open book Listening went on with, about to show its page again.
    func model(for book: UUID) -> ReaderModel? {
        guard let model, model.bookId == book else { return nil }
        model.prepareToReopen()
        return model
    }

    /// A book's page went away.
    func pageClosed(_ model: ReaderModel) {
        guard model.pageClosed() else { return }
        end()
        self.model = model
        model.onListeningEnded = { [weak self, weak model] reason in
            guard let self, let model, self.model === model else { return }
            self.model = nil
            ended = reason.map { (model.bookId, $0) }
        }
    }

    /// A book's page is showing.
    func pageOpened(_ model: ReaderModel) {
        if self.model === model { self.model = nil }
        if model.readAlong.isPageClosed {
            model.onListeningEnded = nil
            model.pageOpened()
        }
        if let ended, ended.book == model.bookId { model.readAlong.endedWithoutPage(ended.reason) }
        ended = nil
    }

    /// A book is opening, in any of the readers.
    func willOpen(_ book: UUID) {
        if let model, model.bookId != book { end() }
    }

    func end() {
        model?.readAlong.stop()
        model = nil
    }

    @objc private func appLeft() { model?.save() }

    @objc private func appCameBack() {
        guard let model else { return }
        Task { await model.checkListening() }
    }
}
