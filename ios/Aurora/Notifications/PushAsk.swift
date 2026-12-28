import Foundation

/// When the app may ask someone to turn on notifications. The rules are Connor's (2026-12-28: ask
/// where alerts are worth having, "just make sure we aren't being annoying"):
///
///   * There is one memory of the answer for every place that can ask (`Place`), so "Not now" in one
///     is "Not now" in all of them, and only one of them shows the card at a time. It stays where it
///     was first seen, except that it leaves Home for a better place once somebody gets to one.
///   * Twice at most, ever. The second time is at least two weeks later, and not on Home.
///   * A card nobody answers goes away by itself after three days of being seen, as a "Not now".
///   * Nobody is asked once iOS has their answer, whatever it was (`PushRegistration.asks`).
///
/// Settings keeps its own button, for whoever changes their mind.
struct PushAsk: Codable, Equatable {
    /// Where the card can stand. In a conversation with a friend it's a slim banner.
    enum Place: String, Codable, CaseIterable { case home, club, vote, chat }

    static let mostTimes = 2
    static let daysUp = 3
    static let rest: TimeInterval = 14 * 86_400

    /// Times the card was turned down or left alone until it went away.
    private(set) var noes = 0
    /// When the last of those was.
    private(set) var lastNo: Date?
    /// Where the card stands now, once it has been seen.
    private(set) var place: Place?
    /// On how many different days it has been seen there, and when last.
    private(set) var days = 0
    private(set) var lastSeen: Date?

    /// Whether this is the last time: its way out then says so.
    var isLast: Bool { noes >= Self.mostTimes - 1 }

    func shows(at here: Place, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let ask = settled(now: now, calendar: calendar)
        guard ask.noes < Self.mostTimes else { return false }
        if let place = ask.place { return place == here || place == .home }
        if let lastNo = ask.lastNo, now.timeIntervalSince(lastNo) < Self.rest { return false }
        return ask.noes == 0 || here != .home
    }

    /// The card came on screen here.
    mutating func seen(at here: Place, now: Date = Date(), calendar: Calendar = .current) {
        guard shows(at: here, now: now, calendar: calendar) else { return }
        self = settled(now: now, calendar: calendar)
        // Moving on from Home isn't a new card: its days go on counting.
        place = here
        if let lastSeen, calendar.isDate(lastSeen, inSameDayAs: now) { return }
        (days, lastSeen) = (days + 1, now)
    }

    mutating func notNow(at now: Date = Date()) {
        (noes, lastNo, place, days, lastSeen) = (noes + 1, now, nil, 0, nil)
    }

    /// With a card that has had its days counted as turned down, on the last day it was seen.
    private func settled(now: Date, calendar: Calendar) -> PushAsk {
        guard place != nil, days >= Self.daysUp, let lastSeen, !calendar.isDate(lastSeen, inSameDayAs: now) else { return self }
        var ask = self
        ask.notNow(at: lastSeen)
        return ask
    }

    // MARK: Kept on this phone, like iOS's own answer

    private static let key = "aurora.push.ask"
    /// The Home card before this one: its "Not now" was for good.
    private static let oldKey = "aurora.push.promptDismissed"

    static func saved(in defaults: UserDefaults = .standard) -> PushAsk {
        if let data = defaults.data(forKey: key), let ask = try? JSONDecoder().decode(PushAsk.self, from: data) { return ask }
        var ask = PushAsk()
        // Someone who turned the old card down has had one of their two. It didn't say when.
        if defaults.bool(forKey: oldKey) { ask.notNow(at: .distantPast) }
        return ask
    }

    func save(in defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    #if DEBUG
    /// Asked twice already, so the card is never in the way of the screen a test opens.
    static var over: PushAsk {
        var ask = PushAsk()
        for _ in 0 ..< mostTimes { ask.notNow() }
        return ask
    }
    #endif
}
