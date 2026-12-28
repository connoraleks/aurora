import Foundation

/// A club's list of books. The website's is src/domain/club-books.ts: same words.
enum ClubBooks {
    /// What starting an Up next book asks while another one is being read: a club reads one at a
    /// time, so the other one ends for everyone.
    static func startQuestion(_ next: String, ending current: String) -> (question: String, detail: String) {
        ("Start \(next) now?", "\(current) ends for everyone and moves to the club's finished books.")
    }
}
