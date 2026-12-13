import AppIntents
import Foundation
import WidgetKit

/// A reading log made from a widget button, waiting to be saved as a `progress_events` row.
struct WidgetLog: Codable, Equatable, Identifiable {
    let id: UUID
    let shelfEntryId: UUID
    let format: String
    /// 0–100.
    let percent: Double
    let page: Int?
    let positionSeconds: Int?
    let createdAt: Date
}

/// What one tap of a widget's + button adds: pages, minutes (audiobooks) or percent (a copy with
/// no length).
struct WidgetLogStep: Equatable {
    enum Kind: String, Codable { case pages, minutes, percent }

    let kind: Kind
    let amount: Int

    static let percentAmount = 5

    /// The step for a book: pages for a copy with a page count, minutes for an audiobook with a
    /// length, else percent.
    static func step(for book: WidgetSnapshot.Book, pages: Int = 10, minutes: Int = 15) -> WidgetLogStep {
        if book.isAudio, book.totalSeconds != nil { return .init(kind: .minutes, amount: minutes) }
        if !book.isAudio, book.totalPages != nil { return .init(kind: .pages, amount: pages) }
        return .init(kind: .percent, amount: percentAmount)
    }

    /// "10 pages", "15 min", "5%".
    var amountText: String {
        switch kind {
        case .pages: "\(amount) pages"
        case .minutes: "\(amount) min"
        case .percent: "\(amount)%"
        }
    }

    var label: String { "+" + amountText }

    /// Today's ring counts a minute of listening as a page.
    var effort: Int { kind == .percent ? 0 : amount }
}

/// Widget buttons and the app's side of them.
///
/// The intents are `LiveActivityIntent`s, so iOS runs them in the app's process (launching it in
/// the background if needed), where the app has registered `send` and `remove` with the signed-in
/// Supabase client. The widget moves as soon as the snapshot is written; the save happens after
/// that. A log that can't be saved yet (offline, app not reachable) waits in the App Group and is
/// saved when the app next opens.
enum WidgetActions {
    /// Saves one log and returns the new `progress_events` id. Set by the app; nil in the extension.
    static var send: ((WidgetLog) async throws -> Int?)?
    /// Deletes a saved `progress_events` row (Undo). Set by the app; nil in the extension.
    static var remove: ((Int) async throws -> Void)?

    /// How long "Logged 10 pages · Undo" stays on the widget.
    static let undoWindow: TimeInterval = 5 * 60

    /// Where one tap would leave the book: nil when it can't move or would reach the end.
    /// Finishing is never done from a widget (100% finishes the book), so the widget offers
    /// "Finish" in the app instead.
    static func next(step: WidgetLogStep, for book: WidgetSnapshot.Book) -> (percent: Double, page: Int?, seconds: Int?, remaining: String?)? {
        let result: (percent: Double, page: Int?, seconds: Int?, remaining: String?)
        switch step.kind {
        case .pages:
            guard let total = book.totalPages, total > 0 else { return nil }
            let page = (book.currentPage ?? 0) + step.amount
            result = (Double(page) / Double(total) * 100, page, nil, "\(total - page) pages left")
        case .minutes:
            guard let total = book.totalSeconds, total > 0 else { return nil }
            let seconds = (book.currentSeconds ?? 0) + step.amount * 60
            result = (Double(seconds) / Double(total) * 100, nil, seconds, timeLeft(total - seconds))
        case .percent:
            result = (book.percent + Double(step.amount), nil, nil, nil)
        }
        guard result.percent < 100 else { return nil }
        return ((result.percent * 100).rounded() / 100, result.page, result.seconds, result.remaining)
    }

    /// Builds the log for one tap and applies it to the snapshot, remembering what it replaced so
    /// it can be undone. Returns nil when the book is gone or the tap would finish it.
    static func apply(step: WidgetLogStep, to entryId: UUID, in snapshot: inout WidgetSnapshot, now: Date = Date(), calendar: Calendar = .current) -> WidgetLog? {
        guard let index = snapshot.reading.firstIndex(where: { $0.id == entryId }) else { return nil }
        let before = snapshot.reading[index]
        guard let move = next(step: step, for: before) else { return nil }
        let undo = WidgetSnapshot.LastLog(
            logId: UUID(), entryId: entryId, text: "Logged \(step.amountText)", at: now, eventId: nil,
            before: before, beforeIndex: index, beforeStreak: snapshot.streak, beforeRings: snapshot.rings
        )
        var book = before
        book.percent = move.percent
        book.remaining = move.remaining
        book.finishText = nil
        snapshot.reading.remove(at: index)
        // The book you just logged becomes the current one.
        snapshot.reading.insert(book, at: 0)
        markReadToday(&snapshot, effort: step.effort, now: now, calendar: calendar)
        snapshot.updatedAt = now
        snapshot.lastLog = undo
        return WidgetLog(id: undo.logId, shelfEntryId: entryId, format: book.format ?? "physical", percent: move.percent,
                         page: move.page, positionSeconds: move.seconds, createdAt: now)
    }

    /// Puts the snapshot back as it was before the last log. Returns the undone log, or nil when
    /// `logId` isn't the last log any more.
    static func undo(_ logId: UUID, in snapshot: inout WidgetSnapshot) -> WidgetSnapshot.LastLog? {
        guard let last = snapshot.lastLog, last.logId == logId else { return nil }
        snapshot.reading.removeAll { $0.id == last.entryId }
        snapshot.reading.insert(last.before, at: min(last.beforeIndex, snapshot.reading.count))
        snapshot.streak = last.beforeStreak
        snapshot.rings = last.beforeRings
        snapshot.lastLog = nil
        return last
    }

    /// Today counts as read: the streak no longer needs today, and today's ring fills.
    static func markReadToday(_ snapshot: inout WidgetSnapshot, effort: Int, now: Date, calendar: Calendar) {
        let today = WidgetSnapshot.Streak.dayFormatter.string(from: now)
        let newDay = snapshot.streak?.day != today
        if let streak = snapshot.streak {
            let v = streak.value(on: now, calendar: calendar)
            let current = (v.atRisk || v.current == 0) ? v.current + 1 : v.current
            snapshot.streak = .init(current: current, atRisk: false, day: today)
        } else {
            snapshot.streak = .init(current: 1, atRisk: false, day: today)
        }
        guard var rings = snapshot.rings else { return }
        for i in rings.indices {
            switch rings[i].key {
            case "today":
                let before = newDay ? 0 : rings[i].value
                rings[i] = .init(key: "today", label: rings[i].label, value: before + effort, target: rings[i].target,
                                 caption: "\(before + effort) of \(rings[i].target) pages")
                if before == 0, let w = rings.firstIndex(where: { $0.key == "week" }), rings[w].value < 7 {
                    rings[w].value += 1
                }
            case "streak":
                rings[i].value = snapshot.streak?.current ?? rings[i].value
            default:
                break
            }
        }
        snapshot.rings = rings
    }

    static func timeLeft(_ seconds: Int) -> String {
        let m = max(0, seconds) / 60
        return m >= 60 ? "\(m / 60)h \(m % 60)m left" : "\(m)m left"
    }

    @MainActor private static var isFlushing = false

    /// Saves every waiting log, oldest first; keeps the ones that fail. One flush at a time, so a
    /// tap while the app is opening can't save the same log twice. A log undone while it was being
    /// saved is deleted again straight away.
    @MainActor static func flush() async {
        guard let send, !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        let waiting = WidgetStore.readPending()
        guard !waiting.isEmpty else { return }
        var failed: Set<UUID> = []
        let cutoff = Date().addingTimeInterval(-14 * 24 * 3600)
        for log in waiting where log.createdAt > cutoff {
            // A log that still can't be saved after two weeks (signed out, book removed) is dropped.
            do {
                let eventId = try await send(log)
                if WidgetStore.readPending().contains(where: { $0.id == log.id }) {
                    // Still wanted: remember the row so Undo can delete it.
                    if let eventId, var snapshot = WidgetStore.read(), snapshot.lastLog?.logId == log.id {
                        snapshot.lastLog?.eventId = eventId
                        WidgetStore.write(snapshot, force: true)
                    }
                } else if let eventId {
                    // Undone while it was on its way.
                    try? await remove?(eventId)
                }
            } catch {
                failed.insert(log.id)
            }
        }
        // Keep the failures, plus anything added while we were sending.
        let handled = Set(waiting.map(\.id)).subtracting(failed)
        WidgetStore.writePending(WidgetStore.readPending().filter { !handled.contains($0.id) })
    }
}

/// The + button on Continue reading.
struct LogReadingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log reading"
    static var description = IntentDescription("Adds pages, minutes or percent to a book you're reading.")
    static var isDiscoverable = false

    @Parameter(title: "Book")
    var entryId: String

    @Parameter(title: "Kind")
    var kind: String

    @Parameter(title: "Amount")
    var amount: Int

    init() {}

    init(entryId: UUID, step: WidgetLogStep) {
        self.entryId = entryId.uuidString
        self.kind = step.kind.rawValue
        self.amount = step.amount
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: entryId), let kind = WidgetLogStep.Kind(rawValue: kind), var snapshot = WidgetStore.read(),
              let log = WidgetActions.apply(step: .init(kind: kind, amount: amount), to: id, in: &snapshot) else { return .result() }
        WidgetStore.write(snapshot, force: true)
        WidgetStore.writePending(WidgetStore.readPending() + [log])
        WidgetCenter.shared.reloadAllTimelines()
        // Don't make the widget wait for the network: it has already moved.
        Task { @MainActor in await WidgetActions.flush() }
        return .result()
    }
}

/// "Undo" after a tap: puts the widget back and removes the log, saved or not.
struct UndoReadingLogIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Undo reading log"
    static var description = IntentDescription("Takes back the last reading log made from a widget.")
    static var isDiscoverable = false

    @Parameter(title: "Log")
    var logId: String

    init() {}

    init(logId: UUID) {
        self.logId = logId.uuidString
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: logId), var snapshot = WidgetStore.read(),
              let undone = WidgetActions.undo(id, in: &snapshot) else { return .result() }
        WidgetStore.write(snapshot, force: true)
        let pending = WidgetStore.readPending()
        WidgetStore.writePending(pending.filter { $0.id != id })
        WidgetCenter.shared.reloadAllTimelines()
        // Already saved: delete the row (the server moves the book back to the previous log).
        if !pending.contains(where: { $0.id == id }), let eventId = undone.eventId, let remove = WidgetActions.remove {
            Task { try? await remove(eventId) }
        }
        return .result()
    }
}
