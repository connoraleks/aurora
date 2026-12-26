import Foundation
import Observation

/// What the reader's clubs said about one book, kept up to date while they read or listen to it.
/// The reader's pages (`ClubMarks`) and the audiobook player (`AudioClub`) both show from here.
/// The database decides what may be seen (20270325000600_passages.sql); this never asks for more
/// than the page or the audio has reached.
@MainActor
@Observable
final class ClubFeed {
    struct Mark: Identifiable {
        var passage: Passage
        let club: BookClubRead
        var id: UUID { passage.id }
    }

    /// The clubs on this book, the ones reading it now first. Empty when there are none, or
    /// offline: then nothing about clubs shows.
    private(set) var clubs: [BookClubRead] = []
    private(set) var marks: [Mark] = []

    let api: AuroraAPI?
    @ObservationIgnored private var bookId: UUID?
    /// How far they are right now; nil while only looking around.
    @ObservationIgnored private var reached: () -> Double? = { nil }
    @ObservationIgnored private var onChange: () -> Void = {}
    /// The nearest mark still ahead: worth asking again once they reach it.
    @ObservationIgnored private var next: Double?
    @ObservationIgnored private var asked = Date.distantPast
    /// Whether the last ask knew how far they are. The book can answer before its page is laid out.
    @ObservationIgnored private var askedWithPlace = false
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var askAgain = false

    /// Between two asks for the same thing (a fast page turner past a mark that isn't open yet).
    private static let restBetweenAsks: TimeInterval = 10
    /// Clubmates write while you read.
    private static let stale: TimeInterval = 5 * 60

    init(api: AuroraAPI?) {
        self.api = api
    }

    func start(bookId: UUID?, reached: @escaping () -> Double?, onChange: @escaping () -> Void = {}) {
        if bookId != self.bookId {
            clubs = []
            marks = []
            next = nil
        }
        self.bookId = bookId
        self.reached = reached
        self.onChange = onChange
        refresh()
    }

    /// They read or listened on: asks again when there is something new to ask for.
    func moved() {
        guard bookId != nil else { return }
        // Asked too early: marks past the logged place would be missing until a later page.
        if !askedWithPlace, reached() != nil { return refresh() }
        let age = Date().timeIntervalSince(asked)
        guard age > Self.restBetweenAsks else { return }
        let arrived = next.flatMap { next in reached().map { $0 >= next } } ?? false
        if arrived || age > Self.stale { refresh() }
    }

    func refresh() {
        guard api != nil, bookId != nil else { return }
        guard asking == nil else {
            askAgain = true
            return
        }
        asking = Task {
            repeat {
                askAgain = false
                await ask()
            } while askAgain
            asking = nil
        }
    }

    /// Reads the marks again and waits for them, after something here changed them.
    func refreshed() async {
        refresh()
        await asking?.value
    }

    /// A sheet changed a passage, or found nothing left on it.
    func changed(_ id: UUID, _ passage: Passage?) {
        guard let i = marks.firstIndex(where: { $0.id == id }) else { return }
        if let passage { marks[i].passage = passage } else { marks.remove(at: i) }
        onChange()
    }

    private func ask() async {
        guard let api, let bookId else { return }
        asked = Date()
        askedWithPlace = reached() != nil
        do {
            let clubs = try await api.passageClubs(bookId: bookId)
            let reached = self.reached()
            var found: [Mark] = []
            var ahead: Double?
            for club in clubs {
                let said = try await api.clubPassages(clubBookId: club.id, reached: reached)
                found += said.passages.map { Mark(passage: $0, club: club) }
                ahead = [ahead, said.next].compactMap { $0 }.min()
            }
            // Another book was opened meanwhile.
            guard bookId == self.bookId else { return askAgain = true }
            self.clubs = clubs
            next = ahead
            marks = found
            onChange()
        } catch {
            // Offline, say: what was there stays, and the next page or return to the app asks again.
            next = next ?? 0
        }
    }
}
