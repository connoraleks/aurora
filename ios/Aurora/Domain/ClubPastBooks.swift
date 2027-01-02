import Foundation

/// The books a club read together, in the app or before it: when it read one, which is its
/// favorite, and which books members have in common might be one it forgot to say. Mirrors
/// src/domain/club-past-books.ts; its test reads the words here.
enum ClubPastBooks {
    /// The month and year a club read a book. Nobody has to remember either.
    struct When: Equatable {
        var year: Int?
        var month: Int?

        /// "Mar 2024", or "2024" when that's all anyone remembers. Nil when it's not known.
        func text(long: Bool = false) -> String? {
            guard let year else { return nil }
            guard let month, ClubPastBooks.months.indices.contains(month - 1) else { return String(year) }
            let name = ClubPastBooks.months[month - 1]
            return "\(long ? name : String(name.prefix(3))) \(String(year))"
        }
    }

    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// How far back the years to pick from go.
    static let yearsBack = 60

    /// The years to pick from, this one first. `today` is "2027-01-01".
    static func years(today: String) -> [Int] {
        let now = Int(today.prefix(4)) ?? 2027
        return (0 ... yearsBack).map { now - $0 }
    }

    /// The months of `year` to pick from, 1 to 12: this year's only up to now.
    static func months(of year: Int, today: String) -> [Int] {
        let now = Int(today.prefix(4)) ?? 2027, month = Int(today.dropFirst(5).prefix(2)) ?? 12
        return (1 ... 12).filter { year < now || $0 <= month }
    }

    /// Most books to add at once.
    static let atOnce = 50
    /// Most ideas to show.
    static let mostIdeas = 20

    /// One book in any edition: its title and first author, so two books that share a title stay two.
    static func key(_ title: String, _ authors: [String]) -> String { SearchMatch.bookKey(title: title, author: authors.first) }

    /// Books several members finished that the club doesn't have yet, in any edition: it may have read them together.
    static func ideas(_ shared: [ClubRoom.Shared], has: [SpaceBook]) -> [ClubRoom.Shared] {
        let ids = Set(has.map(\.id)), taken = Set(has.map { key($0.title, $0.authors) })
        return Array(shared.filter { !ids.contains($0.book.id) && !taken.contains(key($0.book.title, $0.book.authors)) }.prefix(mostIdeas))
    }

    /// Under an idea: "3 of you have read it".
    static func readBy(_ readers: Int) -> String { readers == 2 ? "Two of you have read it" : "\(Words.formatCount(readers)) of you have read it" }

    // MARK: Words

    static let title = "Add past books"
    static let intro = "Books the club read before Book Worms, or outside it. They go on the club's shelf, and nobody gets an alert."
    static let ideasTitle = "Several of you have read these. Was it as a club?"
    static let picked = "On their way to the shelf"
    static let pickedHint = "Say when the club read each one, if you remember."
    static func add(_ n: Int) -> String { n > 0 ? "Add \(Words.counted(n, "book"))" : "Add books" }
    static let pick = "Pick"
    static let taken = "Picked"
    static let unpick = "Leave out"
    static let onShelf = "On the shelf"
    static let reading = "Reading now"
    static let notAdded = "Couldn't add them. Try again."
    static let tooMany = "That's \(atOnce) books. Add these first, then pick more."
    static let none = "Nothing yet. Add what the club read before Book Worms, and it goes on the club's shelf."
    static let edit = "Change"
    static let details = "On the club's shelf"
    static let year = "Year"
    static let month = "Month"
    static let save = "Save"
    static let when = "When the club read it"
    static let noYear = "Not sure"
    static let noMonth = "Just the year"
    static let favorite = "Club favorite"
    static let favoriteHint = "The favorite always has a place on the club's shelf, with a star."
    static let remove = "Take off the shelf"
    static func removeAsk(_ title: String) -> String { "Take \(title) off the club's shelf?" }
    static let removeDetail = "Its discussion goes with it, for everyone."
}
