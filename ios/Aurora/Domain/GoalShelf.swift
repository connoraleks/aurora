import Foundation

/// Home's "Fill your 2027 shelf" card: a yearly goal in books, drawn as a shelf with one book for
/// each. Everything the card says and draws is worked out here, with the same rules and words as the
/// website's `src/domain/goal-shelf.ts`; GoalShelfTests checks both against the same answers.
enum GoalShelf {
    /// A goal offered with one tap, and how often that is: "1 a month", "like 2026".
    struct Pick: Equatable, Identifiable {
        let books: Int
        let says: String
        var id: String { says }
    }

    private static let usual = [Pick(books: 12, says: "1 a month"), Pick(books: 24, says: "2 a month"), Pick(books: 52, says: "1 a week")]

    static func clamp(_ books: Int) -> Int { min(GoalUnit.books.max, max(1, books)) }

    /// The goals to tap, smallest first: three usual ones, and as many as the reader finished in the year before.
    static func picks(year: Int, lastYear: Int?) -> [Pick] {
        guard let lastYear, lastYear >= 1, lastYear <= GoalUnit.books.max else { return usual }
        let like = Pick(books: lastYear, says: "like \(year - 1)")
        return (usual.filter { $0.books != lastYear } + [like]).sorted { $0.books < $1.books }
    }

    /// The number the card starts at: the usual goal that asks for no fewer books than last year, or
    /// last year's own count past those.
    static func start(lastYear: Int?) -> Int {
        let before = lastYear ?? 0
        return clamp([12, 24].first { $0 >= before } ?? before)
    }

    /// How often that is: "About 2 a month", "About 1 every 3 months", "About 1 a week".
    static func rate(_ books: Int) -> String {
        if books == 1 { return "One in the whole year" }
        func half(_ number: Double) -> String {
            let halves = (number * 2).rounded() / 2
            return halves == halves.rounded() ? String(Int(halves)) : String(format: "%.1f", halves)
        }
        if books < 12 {
            let months = Int((12 / Double(books)).rounded())
            return months > 1 ? "About 1 every \(months) months" : "About 1 a month"
        }
        if books < 52 { return "About \(half(Double(books) / 12)) a month" }
        return books < 365 ? "About \(half(Double(books) / 52)) a week" : "About \(half(Double(books) / 365)) a day"
    }

    /// "6 more than 2026", or nil when nothing was finished that year. With `soFar` (December) that year isn't over.
    static func versus(_ books: Int, year: Int, lastYear: Int?, soFar: Bool = false) -> String? {
        guard let lastYear, lastYear > 0 else { return nil }
        let more = books - lastYear
        let than = "\(year - 1)" + (soFar ? " so far" : "")
        if more == 0 { return "Same as \(than)" }
        return "\(Words.formatCount(abs(more))) \(more > 0 ? "more" : "fewer") than \(than)"
    }

    /// The book being read, when it counts toward the goal.
    struct Current: Equatable {
        let title: String
        let percent: Double
    }

    /// What the card says once the goal is set: what fills the next spot on the shelf.
    static func next(books: Int, finished: Int, book: Current?, startsLater: Bool) -> String {
        if startsLater { return "Your goal is set. It starts January 1." }
        if finished >= books { return "Goal reached!" }
        let spot = finished == 0 ? "the first spot" : "the next spot"
        guard let book else { return "Finish a book to fill \(spot)." }
        return Percent.whole(book.percent) < 1
            ? "Finish \(book.title) to fill \(spot)."
            : "\(book.title) is \(Percent.text(book.percent)) of the way to \(spot)."
    }

    // MARK: - The drawing

    /// The most books the shelf draws: past these it's simply full.
    static let most = 90

    struct Spine: Equatable {
        /// How tall it stands, as a share of its row above the board.
        let height: Double
        let color: String
    }

    /// The aurora's own three colors: the shelf and its books look the same on Night, Paper and a theme.
    private static let aurora = ["#e8a44a", "#d9645a", "#7b5ea7"].compactMap { ColorMath.RGB($0) }

    private static func color(at t: Double) -> ColorMath.RGB {
        t >= 0.5 ? aurora[1].mixed(aurora[2], t * 2 - 1) : aurora[0].mixed(aurora[1], t * 2)
    }

    /// The books on the shelf, board by board: up to 30 on one, up to 60 on two, and past that 45 to a
    /// board. `perRow` is how many a full board holds, which every one is spaced for.
    static func layout(_ books: Int) -> (perRow: Int, rows: [[Spine]]) {
        let count = min(clamp(books), most)
        let boards = count <= 30 ? 1 : 2
        let perRow = boards == 1 ? count : count <= 60 ? 30 : 45
        let spines = (0 ..< count).map { i in
            let tall = Double((i * 2_654_435_761) % 4_294_967_296) / 4_294_967_296
            let light = 0.84 + Double((i * 40503 + 77) % 97) / 97 * 0.26
            let base = color(at: count > 1 ? Double(i) / Double(count - 1) : 0)
            return Spine(height: ((boards == 1 ? 0.66 : 0.7) * (1 + tall * 0.24) * 1000).rounded() / 1000,
                         color: ColorMath.RGB(base.r * light, base.g * light, base.b * light).hex)
        }
        return (perRow, (0 ..< boards).map { row in Array(spines[(row * perRow) ..< min(count, (row + 1) * perRow)]) })
    }

    /// How full each spot is once the goal is set, 0 to 1: the books finished, then the one being read.
    static func spots(books: Int, finished: Int, percent: Double?) -> [Double] {
        (0 ..< min(clamp(books), most)).map { i in
            i < finished ? 1 : i == finished ? Double(Percent.whole(percent ?? 0)) / 100 : 0
        }
    }
}
