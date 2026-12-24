import Foundation
import Observation

/// Finds achievements you just earned and hands them to `AchievementUnlockOverlay`, moments
/// after what earned them. One place for the whole app: `perform` and `performed` (every action button), the
/// cheers and a reloaded shelf (progress, finishes, reviews) all say `somethingSaved()`, and
/// nothing else has to know which of them can earn a stamp. Other people earn you achievements
/// too (a cheer, a reply), so a new notification checks as well. The website does the same in
/// src/components/achievement-unlocks.tsx.
@MainActor
@Observable
final class AchievementCenter {
    static let shared = AchievementCenter()

    typealias Catalog = [String: (thresholds: [Int], yearly: Bool)]

    /// Where unlocks come from: the account's API, or a stand-in for tests.
    struct Source {
        /// Awards anything newly reached and returns everything not marked seen yet.
        var unseen: () async throws -> [AchievementUnlock]
        var catalog: () async throws -> Catalog
        var markSeen: () async throws -> Void
    }

    /// New ones waiting to be stamped on screen, one at a time.
    private(set) var queue: [AchievementUnlock] = []
    /// Everything earned before achievements existed, shown as one summary.
    private(set) var summary: [AchievementUnlock] = []
    private(set) var catalog: Catalog = [:]
    /// Bumps when something new was earned, so your trophy case and Home's "Almost there"
    /// reload behind the card.
    private(set) var version = 0

    var hasCard: Bool { !summary.isEmpty || !queue.isEmpty }

    /// Coming back to the app saves nothing, so that checks no more than this often.
    static let gap: TimeInterval = 20

    @ObservationIgnored private var source: Source?
    /// Counts sign-ins, so an answer for the last account never shows on the next one.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var lastCheck: Date?
    /// Shown already. The database keeps returning an unlock until it's marked seen.
    @ObservationIgnored private var announced: Set<String> = []
    @ObservationIgnored private var running = false
    @ObservationIgnored private var askedAgain = false
    /// Long enough for a few quick taps to be one check, too short to notice.
    @ObservationIgnored private let wait: Duration

    init(wait: Duration = .milliseconds(250)) {
        self.wait = wait
    }

    /// Signed in: check now, and from here on.
    func attach(_ source: Source) {
        reset()
        self.source = source
        somethingSaved()
    }

    /// Signed out: nothing of the old account stays.
    func reset() {
        session += 1
        source = nil
        queue = []
        summary = []
        announced = []
        lastCheck = nil
    }

    /// Something was saved that may have earned an achievement. Cheap to call: a burst becomes
    /// one check, and a save during a check gets one more after it.
    func somethingSaved() {
        guard source != nil else { return }
        askedAgain = true
        guard !running else { return }
        running = true
        Task {
            repeat {
                try? await Task.sleep(for: wait)
                askedAgain = false
                await check()
            } while askedAgain
            running = false
        }
    }

    /// The app came to the front.
    func cameBack(now: Date = .now) {
        if Freshness.needsReload(lastLoaded: lastCheck, now: now, gap: Self.gap) { somethingSaved() }
    }

    /// The card's button, or a tap beside it.
    func dismiss() {
        if !summary.isEmpty {
            summary = []
        } else if !queue.isEmpty {
            queue.removeFirst()
        }
        guard !hasCard, let source else { return }
        Task { try? await source.markSeen() }
    }

    private func check() async {
        guard let source else { return }
        let asked = session
        lastCheck = .now
        // A failed check is quiet: the next save tries again.
        guard let unseen = try? await source.unseen() else { return }
        let new = unseen.filter { !announced.contains($0.id) }
        guard !new.isEmpty else { return }
        if catalog.isEmpty, let fresh = try? await source.catalog() { catalog = fresh }
        guard asked == session else { return }
        announced.formUnion(new.map(\.id))
        summary += new.filter(\.backfilled)
        queue += new.filter { !$0.backfilled }
        version += 1
    }
}

extension AchievementCenter.Source {
    init(api: AuroraAPI) {
        self.init(
            unseen: { try await api.syncAchievements() },
            catalog: { try await api.achievementCatalog() },
            markSeen: { try await api.markAchievementsSeen() }
        )
    }
}
