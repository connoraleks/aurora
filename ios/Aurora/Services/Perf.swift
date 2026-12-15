import Foundation
import os

/// Timing marks for the interactions people wait on. They show under Points of Interest in
/// Instruments, and the debug perf harness (ShowcaseDriver) writes them to its log with
/// times, to compare a change before and after.
enum Perf {
    private static let signposter = OSSignposter(subsystem: Bundle.main.bundleIdentifier ?? "aurora", category: .pointsOfInterest)

    #if DEBUG
    /// Set by the showcase harness to collect the marks.
    @MainActor static var sink: ((String) -> Void)?
    #endif

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "aurora", category: "perf")

    /// Times one request of a screen's load: an interval in Instruments, and a "perf" log line
    /// with the milliseconds (`log stream --predicate 'category == "perf"'`), so a slow screen
    /// shows which of its requests held it up.
    static func time<T>(_ name: StaticString, _ work: () async throws -> T) async rethrows -> T {
        let state = signposter.beginInterval(name)
        let start = ContinuousClock.now
        defer {
            signposter.endInterval(name, state)
            let ms = Int((ContinuousClock.now - start) / .milliseconds(1))
            log.notice("\(String(describing: name), privacy: .public) \(ms, privacy: .public) ms")
        }
        return try await work()
    }

    @MainActor
    static func mark(_ name: StaticString) {
        signposter.emitEvent(name)
        #if DEBUG
        sink?("\(name)")
        #endif
    }
}
