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
    /// "Chapter 52", for a log from a shared Audible screenshot (AudibleShare).
    var chapterLabel: String? = nil
    /// The playing speed that screenshot showed.
    var speed: Double? = nil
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

    /// What one tap adds to today's ring for a printed or e-book: its pages (a percent step on a
    /// copy with no page count adds none). Listening is counted by `WidgetActions.apply` as the
    /// pages heard, from how far the tap moves the book.
    var effort: Int { kind == .pages ? amount : 0 }
}

/// Widget buttons and how their logs reach the server.
///
/// The intents are plain `AppIntent`s, so iOS runs them in the widget extension: the widget moves
/// as soon as the snapshot is written, without starting the app. The extension then saves the log
/// itself with the reader's access token (`WidgetAuth`), off the tap's path. A log that can't be
/// saved yet (offline, token expired because the app hasn't run for a while) waits in the App
/// Group and is saved when the app next opens.
enum WidgetActions {
    /// A fresh access token from the app's signed-in client. Set by the app; nil in the extension,
    /// which uses the last token the app shared.
    static var freshAuth: (() async -> WidgetAuth?)?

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
            result = (Double(page) / Double(total) * 100, page, nil, "\(total - page) \(total - page == 1 ? "page" : "pages") left")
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
        // Whole seconds: the log is found on the server again by its book and this time.
        let now = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        guard let index = snapshot.reading.firstIndex(where: { $0.id == entryId }) else { return nil }
        let before = snapshot.reading[index]
        guard let move = next(step: step, for: before) else { return nil }
        let undo = WidgetSnapshot.LastLog(
            logId: UUID(), entryId: entryId, text: "Logged \(step.amountText)", at: now, eventId: nil,
            before: before, beforeIndex: index, beforeStreak: snapshot.streak, beforeRings: snapshot.rings,
            beforeDays: snapshot.days
        )
        var book = before
        book.percent = move.percent
        book.remaining = move.remaining
        book.finishText = nil
        snapshot.reading.remove(at: index)
        // The book you just logged becomes the current one.
        snapshot.reading.insert(book, at: 0)
        // Listening counts as the share of the book heard times its page count, as on the website.
        let listened = before.isAudio ? before.pages(forPercent: move.percent - before.percent) : 0
        markReadToday(&snapshot, effort: before.isAudio ? listened : step.effort,
                      minutes: step.kind == .minutes ? step.amount : 0, now: now, calendar: calendar)
        addToToday(&snapshot, step: step, listenedPages: listened, now: now)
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
        if let days = last.beforeDays { snapshot.days = days }
        snapshot.lastLog = nil
        return last
    }

    /// Takes back the last log, saved or not: the snapshot goes back, and the log leaves the queue
    /// and the server. False when `logId` isn't the last log any more. Call `flush` after it.
    @discardableResult
    static func takeBack(_ logId: UUID) -> Bool {
        guard var snapshot = WidgetStore.read(), let undone = undo(logId, in: &snapshot) else { return false }
        WidgetStore.write(snapshot, force: true)
        WidgetStore.writePending(WidgetStore.readPending().filter { $0.id != logId })
        // It may have been saved already (or be on its way): delete it on the server too.
        WidgetStore.writePendingUndos(WidgetStore.readPendingUndos() + [.init(shelfEntryId: undone.entryId, createdAt: undone.at)])
        WidgetCenter.shared.reloadAllTimelines()
        return true
    }

    /// Today counts as read: the streak no longer needs today, and today's ring fills.
    /// `effort` is pages; `minutes` is time read, for a Today ring that counts minutes.
    static func markReadToday(_ snapshot: inout WidgetSnapshot, effort: Int, minutes: Int = 0, now: Date, calendar: Calendar) {
        let today = WidgetSnapshot.Streak.dayFormatter.string(from: now)
        let newDay = snapshot.streak?.day != today
        if let streak = snapshot.streak {
            let v = streak.value(on: now, calendar: calendar)
            let current = (v.atRisk || v.current == 0) ? v.current + 1 : v.current
            snapshot.streak = .init(current: current, atRisk: false, day: today, longest: streak.longest.map { max($0, current) })
        } else {
            snapshot.streak = .init(current: 1, atRisk: false, day: today)
        }
        guard var rings = snapshot.rings else { return }
        for i in rings.indices {
            switch rings[i].key {
            case "today":
                let before = newDay ? 0 : rings[i].value
                let ring = rings[i]
                let added = ring.countsMinutes ? minutes : effort
                rings[i] = .init(key: "today", label: ring.label, value: before + added, target: ring.target,
                                 caption: "\(before + added) of \(ring.target) \(ring.countsMinutes ? "min" : "pages")", unit: ring.unit)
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

    /// Adds one tap to today's totals, so "this week" on the Book and stats widget moves too.
    static func addToToday(_ snapshot: inout WidgetSnapshot, step: WidgetLogStep, listenedPages: Int = 0, now: Date) {
        guard var days = snapshot.days else { return }
        let today = WidgetSnapshot.Streak.dayFormatter.string(from: now)
        var day = days.first { $0.date == today } ?? .init(date: today, pages: 0, seconds: 0, percent: 0)
        switch step.kind {
        case .pages: day.pages += step.amount
        case .minutes: day.seconds += step.amount * 60
        case .percent: day.percent += Double(step.amount)
        }
        if listenedPages > 0 { day.listenedPages = (day.listenedPages ?? 0) + listenedPages }
        days.removeAll { $0.date == today }
        days.append(day)
        snapshot.days = Array(days.sorted { $0.date < $1.date }.suffix(7))
    }

    static func timeLeft(_ seconds: Int) -> String {
        let m = max(0, seconds) / 60
        return m >= 60 ? "\(m / 60)h \(m % 60)m left" : "\(m)m left"
    }

    @MainActor private static var isFlushing = false

    /// Saves every waiting log and deletes every waiting Undo, oldest first; keeps the ones that
    /// fail. One flush at a time per process; the server check in `WidgetServer.save` stops a log
    /// being saved twice when the app and the widget both try.
    @MainActor static func flush() async {
        guard !isFlushing else { return }
        let waiting = WidgetStore.readPending()
        let undos = WidgetStore.readPendingUndos()
        guard !waiting.isEmpty || !undos.isEmpty else { return }
        isFlushing = true
        defer { isFlushing = false }
        var auth = WidgetStore.readAuth()
        if let freshAuth { auth = await freshAuth() ?? auth }
        guard let auth, auth.isValid() else { return }

        let cutoff = Date().addingTimeInterval(-14 * 24 * 3600)
        var done: Set<UUID> = []
        for log in waiting {
            // A log that still can't be saved after two weeks (signed out, book removed) is dropped.
            guard log.createdAt > cutoff else { done.insert(log.id); continue }
            if (try? await WidgetServer.save(log, auth: auth)) != nil { done.insert(log.id) }
        }
        WidgetStore.writePending(WidgetStore.readPending().filter { !done.contains($0.id) })

        // Undone logs that may have been saved, including any undone while we were saving.
        var deleted: [WidgetUndo] = []
        for undo in WidgetStore.readPendingUndos() {
            if undo.createdAt <= cutoff {
                deleted.append(undo)
            } else if (try? await WidgetServer.delete(entryId: undo.shelfEntryId, createdAt: undo.createdAt, auth: auth)) != nil {
                deleted.append(undo)
            }
        }
        WidgetStore.writePendingUndos(WidgetStore.readPendingUndos().filter { !deleted.contains($0) })
    }
}

/// The + button on Continue reading. Runs in the widget extension, so the widget redraws at once.
struct LogReadingIntent: AppIntent {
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
        // Save after returning, so the widget doesn't wait for the network.
        Task { @MainActor in await WidgetActions.flush() }
        return .result()
    }
}

/// "Undo" after a tap: puts the widget back and removes the log, saved or not.
struct UndoReadingLogIntent: AppIntent {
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
        guard let id = UUID(uuidString: logId), WidgetActions.takeBack(id) else { return .result() }
        Task { @MainActor in await WidgetActions.flush() }
        return .result()
    }
}
