import Foundation

/// The "Back to page 212" pill: after a jump (contents, scrubber, bookmark, link) it offers
/// the place the reader left. Tapping it goes back and offers the jump's target instead, so
/// the reader can flip between the two. It goes away once they turn a few pages, which
/// means they're reading in the new place. `Spot` is how the reader names a place: a
/// `Position` in a book, a page in a comic.
struct JumpBack<Spot: Equatable>: Equatable {
    struct Place: Equatable {
        var position: Spot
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

    /// "Set my place here" moved the saved place: remembers the old one, so a stray tap can be
    /// undone. A move of a point or less is the page they were on anyway.
    mutating func placeMoved(from old: Place, percent oldPercent: Double, to newPercent: Double) {
        if abs(oldPercent - newPercent) > 1 { willJump(from: old) } else { clear() }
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

    /// "Go to page 212", for a page read later on another device (`PlaceRules.offersLate`).
    var offerTitle: String? { place.map { "Go to \($0.label)" } }

    /// "Undo, back to 14%", for a place that was moved.
    var undoTitle: String? { place.map { "Undo, back to \($0.label)" } }
}
