import Foundation
import ReaderKit

/// The "Back to page 212" pill: after a jump (contents, scrubber, bookmark, link) it offers
/// the place the reader left. Tapping it goes back and offers the jump's target instead, so
/// the reader can flip between the two. It goes away once they turn a few pages, which
/// means they're reading in the new place.
struct JumpBack: Equatable {
    struct Place: Equatable {
        var position: Position
        /// "page 212", or the chapter's title when the page number isn't known yet.
        var label: String
    }

    var turnsToForget = 3
    private(set) var place: Place?
    private var turnsSinceJump = 0

    /// Remembers where the reader was, just before a jump.
    mutating func willJump(from place: Place) {
        self.place = place
        turnsSinceJump = 0
    }

    /// A page turn (not a jump).
    mutating func didTurnPage() {
        guard place != nil else { return }
        turnsSinceJump += 1
        if turnsSinceJump >= turnsToForget { place = nil }
    }

    mutating func clear() {
        place = nil
        turnsSinceJump = 0
    }

    /// "Back to page 212".
    var title: String? { place.map { "Back to \($0.label)" } }
}
