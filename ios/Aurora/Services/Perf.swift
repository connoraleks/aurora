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

    @MainActor
    static func mark(_ name: StaticString) {
        signposter.emitEvent(name)
        #if DEBUG
        sink?("\(name)")
        #endif
    }
}
