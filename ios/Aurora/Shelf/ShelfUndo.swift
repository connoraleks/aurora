import Foundation
import Observation
import Supabase

/// One book of a move that took several, as `move_books` in the database answers it and
/// `undo_move_books` takes it back. The website's is in src/domain/shelve.ts.
struct MovedBook: Codable, Sendable {
    let id: UUID
    let point: AnyJSON

    /// How many books one request names: the website's MOVE_AT_ONCE, which says why.
    static let atOnce = 100
}

/// "Finished. Nice one! · Undo": the note after a book moves to another status, wherever that
/// was done (a menu, its own page, a log that reached the end). One for the whole app, because
/// the sheet or menu that moved the book is usually gone by then: every screen with
/// `.bookActions` shows it. The website's is `showNote` in src/components/ui/note.tsx.
@MainActor
@Observable
final class ShelfUndo {
    static let shared: ShelfUndo = {
        #if DEBUG
        // DEBUG `-undoSeconds 30`: the click-through tests, which on a slow Mac can take longer
        // than the 7 seconds to get to Undo.
        let seconds = UserDefaults.standard.double(forKey: "undoSeconds")
        if seconds > 0 { return ShelfUndo(tick: .seconds(seconds / Double(ticks(canUndo: true)))) }
        #endif
        return ShelfUndo()
    }()

    typealias Undo = @MainActor () async throws -> Void

    struct Note: Identifiable {
        let id: Int
        let text: String
        /// Nil when how the book stood before couldn't be read.
        let undo: Undo?
        /// What the note offers, when that isn't Undo.
        var button = "Undo"
    }

    private(set) var note: Note?
    /// Counts the moves taken back, so an open book page reloads what else changed with them.
    private(set) var undone = 0

    @ObservationIgnored private var count = 0
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// Something is over the note (the finish stamp, an achievement's card): its time waits.
    @ObservationIgnored private let isCovered: @MainActor () -> Bool
    @ObservationIgnored private let tick: Duration

    /// Ticks on screen before it goes: 7 seconds with an Undo, 4 without.
    nonisolated static func ticks(canUndo: Bool) -> Int { canUndo ? 28 : 16 }

    init(
        tick: Duration = .milliseconds(250),
        isCovered: @escaping @MainActor () -> Bool = { FinishMoment.shared.isPlaying || AchievementCenter.shared.hasCard }
    ) {
        self.tick = tick
        self.isCovered = isCovered
    }

    /// The same words as `movedNotice` in src/domain/shelve.ts.
    nonisolated static func text(movedTo status: String) -> String {
        status == "finished" ? "Finished. Nice one!" : "Moved to \(Bookcase.statusTitles[status] ?? status)"
    }

    /// A log finishes its book, and says so, only when it reaches the end of one that wasn't finished
    /// already. Any other log says nothing here.
    nonisolated static func finishes(logged percent: Double, from status: String) -> Bool {
        percent >= 100 && status != "finished"
    }

    /// Call once a move is saved, with what `shelfUndoPoint` answered before it.
    func moved(_ entryId: UUID, to status: String, from point: AnyJSON?, api: AuroraAPI) {
        moved(entryId, Self.text(movedTo: status), from: point, api: api)
    }

    func moved(_ entryId: UUID, _ text: String, from point: AnyJSON?, api: AuroraAPI) {
        show(text, undo: point.map { point in { try await api.undoShelfMove(entryId, to: point) } })
    }

    func show(_ text: String, button: String = "Undo", undo: Undo?) {
        count += 1
        let shown = Note(id: count, text: text, undo: undo, button: button)
        Motion.run { note = shown }
        leaving?.cancel()
        leaving = Task { [weak self] in
            var left = Self.ticks(canUndo: undo != nil)
            while left > 0 {
                guard let self else { return }
                try? await Task.sleep(for: self.tick)
                guard !Task.isCancelled else { return }
                if !self.isCovered() { left -= 1 }
            }
            self?.clear()
        }
    }

    func clear() {
        leaving?.cancel()
        guard note != nil else { return }
        Motion.run { note = nil }
    }

    func takenBack() { undone += 1 }
}
