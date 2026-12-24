import Foundation

/// "Read certain books": a goal to read every book on one of your shelves, by a day if you like.
/// It comes with the reading stats; the shelf and its books are the Library's own. Mirrors
/// src/domain/shelf-goals.ts; keep the wording in step.
struct ShelfGoal: Codable, Hashable, Identifiable {
    /// The shelf (a collection) whose books you want to read.
    let shelfId: UUID
    /// YYYY-MM-DD, or nil for whenever you get there.
    let finishBy: String?

    var id: UUID { shelfId }

    struct Count: Hashable {
        let finished: Int
        let total: Int

        init(finished: Int, total: Int) {
            self.finished = finished
            self.total = total
        }

        /// How many of the shelf's books are read.
        init(statuses: [String]) {
            self.init(finished: statuses.filter { $0 == "finished" }.count, total: statuses.count)
        }

        var isDone: Bool { total > 0 && finished >= total }
    }

    /// "2 of 5 finished, by March 20".
    static func line(_ count: Count, finishBy: String?, today: String) -> String {
        if count.total == 0 { return "Nothing on this shelf yet" }
        if count.isDone { return count.total == 1 ? "Finished" : "All \(count.total) finished" }
        let words = "\(count.finished) of \(count.total) finished"
        guard let finishBy else { return words }
        let date = FinishPlan.date(finishBy, today: today)
        return finishBy < today ? "\(words). \(date) has passed." : "\(words), by \(date)"
    }

    /// How often to finish one: "One every 4 weeks gets you there". Nil without a day ahead, or
    /// with nothing left.
    static func pace(_ count: Count, finishBy: String?, today: String) -> String? {
        let left = count.total - count.finished
        guard left > 0, let finishBy, let between = BuddySchedule.daysBetween(today, finishBy), between >= 0 else { return nil }
        if left == 1 { return "One to go" }
        let days = between + 1
        // Rounded down, so keeping to it always gets you there in time.
        let each = days / left
        if each < 1 { return "\((left + days - 1) / days) a day gets you there" }
        let every = each == 1 ? "a day" : each < 14 ? "every \(each) days" : "every \(each / 7) weeks"
        return "One \(every) gets you there"
    }

    /// The covers' order: finished ones first, then what you're reading, then the shelf's own order.
    static func order<Book>(_ books: [Book], status: (Book) -> String) -> [Book] {
        let finished = books.filter { status($0) == "finished" }
        let reading = books.filter { status($0) == "reading" }
        return finished + reading + books.filter { !["finished", "reading"].contains(status($0)) }
    }
}
