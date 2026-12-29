import Foundation

/// A club's next book: what won the vote or waits in Up next, and starting it. The club reads one
/// book at a time and decides when it's done with it, so nothing starts by itself: an admin does
/// it, from the Winner step, the club page or its Books page. The website's is
/// src/domain/club-books.ts: same words.
enum ClubBooks {
    /// What starting a book asks first. `current` is the book being read, which ends; nil for none.
    static func startQuestion(_ next: String, ending current: String?) -> (question: String, detail: String?) {
        ("Start \(next) now?",
         current.map { "\($0) moves to the club's finished books. Its discussion stays open, and everyone keeps their own place." })
    }

    /// Under the question, before the buttons.
    static let startTells = "Everyone in the club gets a note that it started."
    static let notYet = "Not yet"

    /// "3 of 5 have finished it", for whoever decides when the club moves on.
    static func finishedCount(_ done: Int, of members: Int) -> String {
        if members <= 1 { return done > 0 ? "You've finished it" : "You haven't finished it yet" }
        if done <= 0 { return "Nobody has finished it yet" }
        if done >= members { return "Everyone has finished it" }
        return "\(done) of \(members) \(done == 1 ? "has" : "have") finished it"
    }

    /// Under the Start button.
    static func waitsUntilStarted(_ title: String) -> String { "\(title) waits in Up next until you start it." }

    /// For members, who can't start it: what it's waiting for.
    static func startsWhen(_ current: String?, count: String) -> String {
        current.map { "An admin starts it when the club is done with \($0). \(count)." } ?? "An admin starts it when the club is ready."
    }

    /// The winner on the club's page while it waits. One book on its own is chosen, not voted for.
    static func winnerRow(_ title: String, nominations: Int, isAdmin: Bool, current: String?) -> (title: String, detail: String) {
        (nominations > 1 ? "\(title) won the vote" : "\(title) is next",
         isAdmin ? "Up next, when you're ready" : current.map { "Up next, after \($0)" } ?? "Up next")
    }

    /// Under the winner once the club reads it: "Started today. Finish by January 31."
    static func startedLine(startedAt: String?, finishBy: String?, today: String, zone: TimeZone = .current) -> String {
        let day = startedAt.flatMap(Timestamp.date).map { DateFormatting.text($0, "yyyy-MM-dd", zone: zone) }
        let began = day.map { (BuddySchedule.daysBetween($0, today) ?? 0) <= 0 ? "Started today." : "Started \(FinishPlan.date($0, today: today))." }
        return [began, finishBy.map { "Finish by \(FinishPlan.date($0, today: today))." }].compactMap { $0 }.joined(separator: " ")
    }
}
