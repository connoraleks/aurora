import Foundation

/// One sitting with a book on this phone: when, and from where to where.
/// Logged locally; feeds the "On this phone" reading-time numbers.
struct ReadingSession: Codable, Identifiable, Equatable {
    let id: UUID
    let bookId: UUID
    let startedAt: Date
    var endedAt: Date
    let startPercent: Double
    var endPercent: Double
    /// Seconds in between that weren't reading: the audiobook Listening follows was paused.
    /// Nil for none, and in sittings from before this was kept.
    var paused: TimeInterval?

    var seconds: TimeInterval { max(0, endedAt.timeIntervalSince(startedAt) - (paused ?? 0)) }
    var percentRead: Double { max(0, endPercent - startPercent) }

    /// Reading got to here; `paused` of the time since the last such moment wasn't reading.
    mutating func goesOn(to now: Date, percent: Double, paused: TimeInterval) {
        endedAt = now
        endPercent = percent
        if paused > 0 { self.paused = (self.paused ?? 0) + paused }
    }

    /// The sitting is over. The time since the last page turn counts too, without its pauses,
    /// and capped so a forgotten book doesn't inflate it.
    mutating func ends(at now: Date, lastActivity: Date, percent: Double, paused: TimeInterval) {
        let tail = min(max(0, now.timeIntervalSince(lastActivity) - paused), 5 * 60)
        endedAt = lastActivity.addingTimeInterval(tail)
        endPercent = percent
    }
}

/// Groups sessions into days and totals, for the stats screen.
enum ReadingSessionSummary {
    struct Totals: Equatable {
        var seconds: TimeInterval = 0
        var sessions = 0
        var percent: Double = 0
    }

    static func totals(_ sessions: [ReadingSession], from: Date, to: Date = .distantFuture) -> Totals {
        var t = Totals()
        for s in sessions where s.startedAt >= from && s.startedAt < to {
            t.seconds += s.seconds
            t.sessions += 1
            t.percent += s.percentRead
        }
        return t
    }

    /// Seconds per day for the last `days` days, oldest first.
    static func daily(_ sessions: [ReadingSession], days: Int, now: Date = Date(), calendar: Calendar = .current) -> [(day: Date, seconds: TimeInterval)] {
        let today = calendar.startOfDay(for: now)
        return (0 ..< days).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today)!
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            return (day, totals(sessions, from: day, to: next).seconds)
        }
    }
}

/// Persists sessions in the app's own storage.
@MainActor
@Observable
final class SessionLog {
    private(set) var sessions: [ReadingSession] = []
    private static let url = LibraryStore.rootDirectory.appendingPathComponent("sessions.json")
    /// Sessions shorter than this aren't worth keeping.
    static let minimumSeconds: TimeInterval = 30

    init() {
        guard let data = try? Data(contentsOf: Self.url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        sessions = (try? decoder.decode([ReadingSession].self, from: data)) ?? []
    }

    func upsert(_ session: ReadingSession) {
        guard session.seconds >= Self.minimumSeconds else { return }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.append(session)
        }
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(sessions) else { return }
        try? data.write(to: Self.url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
