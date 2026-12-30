import Foundation

/// Runs a page's load one at a time. Asked while one is running, it goes once more when that one
/// ends, so a change you just made (accept, join, leave) is never missed.
@MainActor
final class SoloLoad {
    private(set) var isRunning = false
    private var goesAgain = false

    nonisolated init() {}

    /// Returns when the loading is done, or at once when it was already on its way.
    ///
    /// In a task of its own: the page's `.task` is canceled when the page goes off screen for
    /// a moment (a link that closes the club page above it), and the load that goes once more
    /// would run inside that canceled task and fail too ("Couldn't load your clubs").
    func run(_ load: @escaping @MainActor () async -> Void) async {
        guard !isRunning else {
            goesAgain = true
            return
        }
        isRunning = true
        await Task {
            repeat {
                goesAgain = false
                await load()
            } while goesAgain
            isRunning = false
        }.value
    }
}
