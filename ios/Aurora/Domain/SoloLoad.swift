import Foundation

/// Runs a page's load one at a time. Asked while one is running, it goes once more when that one
/// ends, so a change you just made (accept, join, leave) is never missed.
@MainActor
final class SoloLoad {
    private var running: Task<Void, Never>?
    private var goesAgain = false

    var isRunning: Bool { running != nil }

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
        let task = Task {
            repeat {
                goesAgain = false
                await load()
            } while goesAgain
            running = nil
        }
        running = task
        await task.value
    }

    /// For a page that comes into view and an app that comes to the front, which both happen as the
    /// app opens: waits for the load on its way and goes once more only if that one failed. Not
    /// again either when it loaded moments ago.
    func runIfStale(since lastLoaded: () -> Date?, _ load: @escaping @MainActor () async -> Void) async {
        while let running { await running.value }
        guard Freshness.needsReload(lastLoaded: lastLoaded()) else { return }
        await run(load)
    }
}
