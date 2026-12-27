import Foundation

/// The labels on a bookcase's shelf edge: what each one says, under a book, a stack, an empty
/// series slot or a keepsake. Every label has two lines, so none is left half empty: a name,
/// then your stars, how far you are, or the author when there's neither. Only shelves with a
/// style have them, and only in the covers view: a spine already carries its title.
/// Mirrors src/domain/shelf-label.ts; the tests on both sides use the same cases.
struct ShelfLabel: Equatable {
    enum Second: Equatable {
        /// 1 to 10, in half stars.
        case stars(Int)
        /// A place in the book, 0 to 100.
        case progress(Double)
        case text(String)
    }

    /// The book's number in its series ("#2"), before the title.
    var number: String? = nil
    let title: String
    let second: Second
    /// A small note at the end of the second line: the year a stacked book was read.
    var end: String? = nil
    /// The person a lent or borrowed book is with, drawn small before the second line.
    var who: Person? = nil

    /// A lent or borrowed book's second line in words, where it isn't on a shelf's edge:
    /// "With Ana, 34%".
    var words: String {
        switch second {
        case .stars: return ""
        case .text(let text): return text
        case .progress(let percent):
            guard let who else { return Percent.text(percent) }
            return "With \(Lending.firstName(who)), \(Percent.text(percent))"
        }
    }

    /// `note` is what the shelf says beside its books: a number in the series, the year read.
    static func book(title: String, author: String?, status: String, percent: Double, rating: Int?, note: BookNote = BookNote()) -> ShelfLabel {
        let second: Second = if status == "reading" { .progress(percent) } else if let rating { .stars(rating) } else { .text(author ?? "") }
        return ShelfLabel(number: note.number.map { "#\(seriesNumber($0))" }, title: title, second: second, end: note.year)
    }

    /// `years` is when its books were read, over more than one year ("2024–26").
    static func stack(_ name: String, count: Int, years: String? = nil) -> ShelfLabel {
        ShelfLabel(title: name, second: .text(Bookcase.countLabel(count)), end: years)
    }

    /// The stars under a stack on a thin edge (1 to 10 halves): the average of the ratings its
    /// books have, to the nearest half star. Nil when none is rated.
    static func stackRating(_ ratings: [Int?]) -> Int? {
        let rated = ratings.compactMap { $0 }
        return rated.isEmpty ? nil : Int((Double(rated.reduce(0, +)) / Double(rated.count)).rounded())
    }

    /// A book of a series that isn't in the library.
    static func missing(_ title: String, position: Double? = nil) -> ShelfLabel {
        ShelfLabel(number: position.map { "#\(seriesNumber($0))" }, title: title, second: .text("Not in your library"))
    }

    /// A keepsake: its name and the stamp it came with.
    static func keepsake(_ keepsake: Keepsake) -> ShelfLabel {
        ShelfLabel(title: keepsake.name, second: .text(keepsake.stampName))
    }
}

/// What a stack or a series says beside a book: its number there and the year it was read.
struct BookNote: Equatable {
    var number: Double? = nil
    var year: String? = nil

    /// As one small line ("#2 · 2025"), or nil when there's nothing to say.
    var text: String? {
        let parts = [number.map { "#\(seriesNumber($0))" }, year].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
