import Foundation

/// A year in color: a share picture with a square for every day, in the color of the book the
/// reader was reading. The website picks each day's book and draws it; this holds its words and
/// when to offer it. Mirrors src/domain/year-color.ts, whose test checks the words match.
enum YearColor {
    /// On its button.
    static func title(_ year: Int) -> String { "My \(year) in color" }

    static let symbol = "square.grid.3x3"

    /// Under the picture.
    static let note = "Days come from what you logged and, for books you brought in, from their start and finish dates. Days in a private book are plain."

    /// Read out for the picture.
    static let alt = "Your year as a square for every day, colored by the book you were reading"

    static func fileName(_ year: Int) -> String { "\(year)-in-color.png" }

    /// Before this many, the picture is mostly blank squares.
    static let minDays = 30
    static let minBooks = 5

    /// The years worth offering: this one once it has enough in it, and in January last year too.
    /// All Stats knows of last year is what's been read and finished in all, so that decides it.
    static func years(_ stats: ReadingStats) -> [Int] {
        years(today: stats.today,
              year: (stats.year.activeDays, stats.year.booksFinished),
              allTime: (stats.allTime.activeDays, stats.allTime.booksFinished))
    }

    /// `today` is YYYY-MM-DD.
    static func years(today: String, year: (days: Int, books: Int), allTime: (days: Int, books: Int)) -> [Int] {
        func enough(_ read: (days: Int, books: Int)) -> Bool { read.days >= minDays || read.books >= minBooks }
        guard let now = Int(today.prefix(4)) else { return [] }
        var years: [Int] = []
        if today.dropFirst(5).prefix(2) == "01", enough(allTime) { years.append(now - 1) }
        if enough(year) { years.append(now) }
        return years
    }
}
