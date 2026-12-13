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

/// What a widget's + button adds.
enum WidgetLogStep: String, AppEnum {
    case pages
    case minutes
    case percent

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Amount"
    static var caseDisplayRepresentations: [WidgetLogStep: DisplayRepresentation] = [
        .pages: "10 pages",
        .minutes: "15 minutes",
        .percent: "5 percent",
    ]

    /// The step for a book: pages for a copy with a page count, minutes for an audiobook with a
    /// length, else percent.
    static func step(for book: WidgetSnapshot.Book) -> WidgetLogStep {
        if book.isAudio, book.totalSeconds != nil { return .minutes }
        if !book.isAudio, book.totalPages != nil { return .pages }
        return .percent
    }

    static let pageStep = 10
    static let seconds = 15 * 60
    static let percentStep = 5.0

    var label: String {
        switch self {
        case .pages: "+10 pages"
        case .minutes: "+15 min"
        case .percent: "+5%"
        }
    }

    /// Today's ring counts a minute of listening as a page.
    var effort: Int {
        switch self {
        case .pages: WidgetLogStep.pageStep
        case .minutes: WidgetLogStep.seconds / 60
        case .percent: 0
        }
    }
}

/// Widget buttons and the app's side of them.
///
/// The button's intent is a `LiveActivityIntent`, so iOS runs it in the app's process (launching it
/// in the background if needed), where the app has registered `send` to save the log with the
/// signed-in Supabase client. If the app can't be reached (or the save fails, e.g. offline), the log
/// waits in the App Group and the app saves it the next time it opens. Either way the widget moves
/// at once, from the snapshot.
enum WidgetActions {
    /// Saves one log to the server. Set by the app at launch; nil inside the widget extension.
    static var send: ((WidgetLog) async throws -> Void)?

    /// Where one press would leave the book: nil when it can't move or would reach the end.
    /// Finishing is never done from a widget (100% finishes the book), so the widget offers
    /// "Finish" in the app instead.
    static func next(step: WidgetLogStep, for book: WidgetSnapshot.Book) -> (percent: Double, page: Int?, seconds: Int?, remaining: String?)? {
        let result: (percent: Double, page: Int?, seconds: Int?, remaining: String?)
        switch step {
        case .pages:
            guard let total = book.totalPages, total > 0 else { return nil }
            let page = (book.currentPage ?? 0) + WidgetLogStep.pageStep
            result = (Double(page) / Double(total) * 100, page, nil, "\(total - page) pages left")
        case .minutes:
            guard let total = book.totalSeconds, total > 0 else { return nil }
            let seconds = (book.currentSeconds ?? 0) + WidgetLogStep.seconds
            result = (Double(seconds) / Double(total) * 100, nil, seconds, timeLeft(total - seconds))
        case .percent:
            result = (book.percent + WidgetLogStep.percentStep, nil, nil, nil)
        }
        guard result.percent < 100 else { return nil }
        return ((result.percent * 100).rounded() / 100, result.page, result.seconds, result.remaining)
    }

    /// Builds the log for one press and applies it to the snapshot. Returns nil when the book is
    /// gone or the press would finish it.
    static func apply(step: WidgetLogStep, to entryId: UUID, in snapshot: inout WidgetSnapshot, now: Date = Date(), calendar: Calendar = .current) -> WidgetLog? {
        guard let index = snapshot.reading.firstIndex(where: { $0.id == entryId }) else { return nil }
        var book = snapshot.reading[index]
        guard let move = next(step: step, for: book) else { return nil }
        book.percent = move.percent
        book.remaining = move.remaining
        book.finishText = nil
        snapshot.reading.remove(at: index)
        // The book you just logged becomes the current one.
        snapshot.reading.insert(book, at: 0)
        markReadToday(&snapshot, effort: step.effort, now: now, calendar: calendar)
        snapshot.updatedAt = now
        return WidgetLog(id: UUID(), shelfEntryId: entryId, format: book.format ?? "physical", percent: move.percent,
                         page: move.page, positionSeconds: move.seconds, createdAt: now)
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
    /// press while the app is opening can't save the same log twice.
    @MainActor static func flush() async {
        guard let send, !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        var waiting = WidgetStore.readPending()
        guard !waiting.isEmpty else { return }
        var kept: [WidgetLog] = []
        let cutoff = Date().addingTimeInterval(-14 * 24 * 3600)
        for log in waiting where log.createdAt > cutoff {
            // A log that still can't be saved after two weeks (signed out, book removed) is dropped.
            do { try await send(log) } catch { kept.append(log) }
        }
        // Logs added while we were sending stay queued too.
        let added = WidgetStore.readPending().filter { new in !waiting.contains(new) }
        waiting = kept + added
        WidgetStore.writePending(waiting)
    }
}

/// The + button on Continue reading and the reading list.
struct LogReadingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log reading"
    static var description = IntentDescription("Adds 10 pages, 15 minutes or 5% to a book you're reading.")
    static var isDiscoverable = false

    @Parameter(title: "Book")
    var entryId: String

    @Parameter(title: "Amount")
    var step: WidgetLogStep

    init() {}

    init(entryId: UUID, step: WidgetLogStep) {
        self.entryId = entryId.uuidString
        self.step = step
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: entryId), var snapshot = WidgetStore.read(),
              let log = WidgetActions.apply(step: step, to: id, in: &snapshot) else { return .result() }
        WidgetStore.write(snapshot)
        WidgetStore.writePending(WidgetStore.readPending() + [log])
        WidgetCenter.shared.reloadAllTimelines()
        await WidgetActions.flush()
        return .result()
    }
}
