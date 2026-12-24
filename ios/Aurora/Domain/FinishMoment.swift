import Foundation
import Observation
import UIKit

/// What plays when you finish a book today: a quiet "Finished" stamp with the date pressed
/// onto the screen, the stamp with confetti falling behind it, or nothing. Chosen in
/// Settings → Appearance and saved on the account (user_settings.finish_moment), so the
/// website matches. Mirrors src/domain/finish-moment.ts.
enum FinishMomentStyle: String, CaseIterable, Identifiable {
    // "nothing", not "none": `.none` would read as a missing value wherever one is optional.
    case stamp, confetti, nothing = "none"

    static let standard = FinishMomentStyle.stamp

    var id: String { rawValue }

    var label: String {
        switch self {
        case .stamp: "A quiet stamp"
        case .confetti: "Confetti"
        case .nothing: "Nothing"
        }
    }

    var hint: String {
        switch self {
        case .stamp: "A Finished stamp with the date presses onto the page for a moment."
        case .confetti: "The Finished stamp, with confetti falling behind it."
        case .nothing: "The book moves to Read, and that's all."
        }
    }

    /// How long it is on screen.
    var seconds: Double {
        switch self {
        case .stamp: 2.2
        case .confetti: 3.0
        case .nothing: 0
        }
    }

    /// A stored value, or the stamp when it's missing or one this app doesn't know.
    static func parse(_ value: String?) -> FinishMomentStyle {
        value.flatMap(FinishMomentStyle.init(rawValue:)) ?? standard
    }
}

/// One piece of confetti: where it starts, when, how far it drifts and turns, and its color (0 to 3).
struct ConfettiPiece: Equatable, Identifiable {
    let id: Int
    /// Start, in percent of the width.
    let left: Double
    let delay: Double
    let duration: Double
    /// Sideways drift over the fall, in points (either way).
    let drift: Double
    /// Turns over the fall, in degrees.
    let turn: Double
    /// Width in points; pieces are a little taller than wide.
    let size: Double
    let tone: Int

    static let count = 36

    /// The same confetti every time (no dice), the same shower the website draws: spread
    /// across the width, falling for 1.6 to 2.4 seconds.
    static func shower(_ count: Int = ConfettiPiece.count) -> [ConfettiPiece] {
        var seed = 20_261_217
        func next() -> Double {
            seed = (seed * 48271) % 2_147_483_647
            return Double(seed) / 2_147_483_647
        }
        return (0 ..< count).map { i in
            // The same order of draws as confettiPieces() in src/domain/finish-moment.ts.
            let left = ((Double(i) + next()) / Double(count) * 1000).rounded() / 10
            let delay = (next() * 500).rounded() / 1000
            let duration = (1600 + (next() * 800).rounded()) / 1000
            let drift = ((next() - 0.5) * 160).rounded()
            let turn = ((next() - 0.5) * 1080).rounded()
            let size = 6 + (next() * 4).rounded()
            return ConfettiPiece(id: i, left: left, delay: delay, duration: duration, drift: drift, turn: turn, size: size, tone: i % 4)
        }
    }
}

/// Plays the finish moment. The API calls `bookFinished` once a book is saved as finished
/// today; the reader remembers a book finished on its last page and plays when it closes,
/// so the stamp never lands on the page you are still reading. `FinishMomentOverlay` draws
/// whatever is `playing`.
@MainActor
@Observable
final class FinishMoment {
    static let shared = FinishMoment()

    struct Play: Equatable, Identifiable {
        let id: Int
        let style: FinishMomentStyle
        /// "DEC 17, 2026"
        let date: String
    }

    /// The account's choice, kept on the device so it is right before the network answers.
    private(set) var style: FinishMomentStyle
    /// This device only: a short buzz as the stamp lands.
    var buzzes: Bool {
        didSet { defaults.set(buzzes, forKey: Key.buzz) }
    }
    private(set) var playing: Play?
    /// From the finish being saved until the moment is off the screen, the short wait before the
    /// stamp lands included: a new achievement's card waits for it.
    private(set) var isPlaying = false
    /// Open sheets that draw the moment themselves (Settings); the app's root leaves it to them.
    private(set) var sheets = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var plays = 0
    @ObservationIgnored private var finishedInReader = false
    @ObservationIgnored private var running: Task<Void, Never>?

    private enum Key {
        static let style = "aurora.finishMoment"
        static let buzz = "finishMoment.buzz"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        style = FinishMomentStyle.parse(defaults.string(forKey: Key.style))
        buzzes = defaults.object(forKey: Key.buzz) as? Bool ?? true
    }

    /// The account's choice, as loaded or just picked in Settings.
    func store(_ style: FinishMomentStyle) {
        self.style = style
        defaults.set(style.rawValue, forKey: Key.style)
    }

    /// Whether finishing a copy plays the moment: you chose one, the copy wasn't finished
    /// already, and it isn't a single comic issue (a run of twenty would stamp twenty times).
    nonisolated static func plays(style: FinishMomentStyle, wasStatus: String, comicKind: String?) -> Bool {
        style != .nothing && wasStatus != "finished" && comicKind != "issue"
    }

    /// Whether `bookFinished` would play for this copy.
    func willPlay(for entry: ShelfEntry) -> Bool {
        Self.plays(style: style, wasStatus: entry.status, comicKind: entry.book.comicKind)
    }

    /// Call once a book has been saved as finished today. `entry` is the copy as it was before.
    func bookFinished(_ entry: ShelfEntry) {
        guard willPlay(for: entry) else { return }
        // A sheet that saved it (Log progress) is sliding away: land once it has.
        play(style, after: 0.4)
    }

    /// The in-app reader reached the last page of a linked book. Nothing plays yet.
    func reachedEndInReader() {
        if style != .nothing { finishedInReader = true }
    }

    /// The reader closed: now the stamp can land, if the book was finished in it.
    func readerClosed() {
        guard finishedInReader else { return }
        finishedInReader = false
        play(style, after: 0.5)
    }

    func sheetOpened() { sheets += 1 }
    func sheetClosed() { sheets = max(0, sheets - 1) }

    /// Settings: shows a choice straight away.
    func preview(_ style: FinishMomentStyle) {
        play(style, after: 0)
    }

    private func play(_ style: FinishMomentStyle, after delay: Double, now: Date = Date()) {
        guard style != .nothing else { return }
        plays += 1
        let play = Play(id: plays, style: style, date: Self.stampDate(now))
        isPlaying = true
        running?.cancel()
        running = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let self, !Task.isCancelled else { return }
            self.playing = play
            if self.buzzes { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            UIAccessibility.post(notification: .announcement, argument: "Finished.")
            try? await Task.sleep(for: .seconds(style.seconds + 0.1))
            if self.playing?.id == play.id { self.playing = nil }
            // Unless a newer one has taken over.
            if self.plays == play.id { self.isPlaying = false }
        }
    }

    /// The date on the stamp: "DEC 17, 2026", in the phone's own day.
    nonisolated static func stampDate(_ date: Date, calendar: Calendar = .current) -> String {
        let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day, months.indices.contains(month - 1) else { return "" }
        return "\(months[month - 1]) \(day), \(year)"
    }
}
