import UIKit

/// Keeps the screen on over a book or a comic, for as long as somebody seems to be there. A book
/// left open would otherwise light the phone all night, telling the account every few seconds that
/// it is still being read. After twenty minutes on one page the phone may sleep as it does anywhere.
@MainActor
final class KeepAwake {
    enum Reason: Equatable {
        /// "Keep the screen awake" is on: until no page has turned for a while.
        case reading
        /// A narrator is reading aloud, and the page follows: for as long as that goes on.
        case narrator
    }

    private let patience: Duration
    private let keepOn: @MainActor (Bool) -> Void
    private var lapse: Task<Void, Never>?

    init(patience: Duration = .seconds(20 * 60), keepOn: @escaping @MainActor (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }) {
        self.patience = patience
        self.keepOn = keepOn
    }

    /// Said again with each page turned, which starts the wait over. Nil when nothing keeps it on.
    func update(_ reason: Reason?) {
        lapse?.cancel()
        lapse = nil
        keepOn(reason != nil)
        guard reason == .reading else { return }
        lapse = Task { [patience, keepOn] in
            try? await Task.sleep(for: patience)
            if !Task.isCancelled { keepOn(false) }
        }
    }
}
