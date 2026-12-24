import Foundation

/// How a percent is rounded for showing. Three kinds, and every screen, widget and
/// extension uses these so they agree with each other and with the website
/// (`src/domain/progress.ts`: `wholePercent`, `percentText`, `reachPercent`, `amountPercent`):
///
/// - a place in a book (how far someone is) rounds DOWN, so 99.6% never reads as 100%;
/// - a place something waits at ("opens when you reach 43%") rounds UP, so by the time a
///   reader's own number says 43% it has opened;
/// - an amount (a club's average, how much of a book was read in a day) rounds to the
///   nearest whole.
///
/// `src/domain/percent.test.ts` fails when a string rounds a percent by hand (an `Int(...)`
/// with a percent sign after it), and `PercentTests` checks the same numbers it does.
enum Percent {
    /// The whole percent for a place in a book: rounded down, kept within 0 to 100.
    static func whole(_ place: Double) -> Int {
        guard place.isFinite else { return 0 }
        return Int(min(100, max(0, place)).rounded(.down))
    }

    /// "42%" for a place in a book.
    static func text(_ place: Double) -> String { "\(whole(place))%" }

    /// The whole percent to name for something that opens once a reader reaches a place.
    static func reach(_ place: Double) -> Int {
        guard place.isFinite else { return 0 }
        return Int(min(100, max(0, place)).rounded(.up))
    }

    /// The whole percent for an amount, not a place: nearest, and never below zero.
    /// Halves round up, as `Math.round` does on the website.
    static func amount(_ amount: Double) -> Int {
        guard amount.isFinite else { return 0 }
        return Int((max(0, amount) + 0.5).rounded(.down))
    }
}
