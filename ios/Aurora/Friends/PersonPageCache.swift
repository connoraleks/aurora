import Foundation

/// Profiles kept in memory, so a profile you opened before (and your own, fetched ahead of
/// time) shows at once and refreshes underneath instead of behind a spinner.
///
/// The load runs off the main actor: timed in the simulator, the profile's requests took
/// 0.3-1 s, but its start waited 0.2-1.9 s for the main thread while the sheet was being
/// presented. One request at a time per profile: a prefetch still running is shared.
@MainActor
enum PersonPageCache {
    private static var pages: [String: (page: PersonPage, at: Date)] = [:]
    private static var inFlight: [String: Task<PersonPage?, Never>] = [:]
    /// Each page's theme, Top 8 and the rest (profile_space()), so a page seen before opens in
    /// its own theme at once instead of waiting on the network.
    private static var spaces: [String: ProfileSpace] = [:]

    static func cachedSpace(_ username: String) -> ProfileSpace? {
        spaces[username.lowercased()]
    }

    static func keep(_ space: ProfileSpace, for username: String) {
        spaces[username.lowercased()] = space
    }

    static func cached(_ username: String) -> PersonPage? {
        pages[username.lowercased()]?.page
    }

    /// A profile changed on this phone since it was fetched.
    static func keep(_ page: PersonPage) {
        let key = page.person.username.lowercased()
        pages[key] = (page, pages[key]?.at ?? Date())
    }

    /// Fetches the profile and keeps it. `joinRunning` shares a fetch already under way (the
    /// first load); a reload after a change starts its own.
    static func load(_ username: String, api: AuroraAPI, joinRunning: Bool = true) async -> PersonPage? {
        let key = username.lowercased()
        if joinRunning, let running = inFlight[key] { return await running.value }
        let task = Task.detached(priority: .userInitiated) {
            try? await Perf.time("profile.load") { try await api.person(username: key) }
        }
        inFlight[key] = task
        let page = await task.value
        if inFlight[key] == task { inFlight[key] = nil }
        if let page { pages[key] = (page, Date()) }
        return page
    }

    /// Your own profile, fetched in the background while nothing else is going on, unless a
    /// copy from the last minute is already here.
    static func prefetch(_ username: String, api: AuroraAPI) {
        let key = username.lowercased()
        if inFlight[key] != nil { return }
        if let kept = pages[key], Date().timeIntervalSince(kept.at) < 60 { return }
        Task { _ = await load(key, api: api) }
    }

    /// Signed out: nothing of the old account stays.
    static func clear() {
        inFlight.values.forEach { $0.cancel() }
        inFlight = [:]
        pages = [:]
        spaces = [:]
    }
}
