import Foundation

/// What the club library says about its books, the same as the website's src/domain/club-library.ts:
/// the label on the shelf's edge, who is where, and the notes. ClubLibraryTests repeats the
/// website's test cases.
///
/// "Free for everyone" means a Standard Ebooks or LibriVox edition: both only take books that are
/// out of copyright in the US. The club never learns which books or files a member has. A book's
/// label about your copy is worked out on this device alone.
enum ClubLibrary {
    static let freeNote = "Out of copyright in the US. If you live somewhere else, check your country's rules."
    static let libraryNote = "Your own copies open from your own storage. The club never sees which books you have."
    /// Where the club lends books too.
    static let lendingLibraryNote = "Your own copies open from your own storage. The club only sees the books you share here."
    static let ownCopyNote = "Everyone opens their own copy. The club only sees your progress."
    static let addNote = "Any member can add one. Only books that are out of copyright in the US show up here, because everyone in the club can open them."

    /// Someone's copy of a book in the library, as far as you may see it.
    struct Copy: Decodable, Equatable {
        let userId: UUID
        let bookId: UUID
        let status: String
        let progressPercent: Double
        /// 1 to 10, in half stars.
        let rating: Int?

        enum CodingKeys: String, CodingKey {
            case status, rating
            case userId = "user_id"
            case bookId = "book_id"
            case progressPercent = "progress_percent"
        }
    }

    /// What a book can be had as: free editions, or the files you have.
    struct Editions: Equatable {
        var ebook = false
        var audiobook = false

        /// "Ebook and audiobook", under a book in "Add a free book".
        var text: String {
            if ebook && audiobook { return "Ebook and audiobook" }
            return audiobook ? "Audiobook" : "Ebook"
        }

        /// "Read or listen", on the shelf's edge.
        var openText: String {
            if ebook && audiobook { return "Read or listen" }
            return audiobook ? "Listen" : "Read"
        }
    }

    // MARK: Labels

    /// Your place in a book comes first on its label, wherever it stands: your bar, then your stars.
    private static func yours(_ copy: Copy?) -> ShelfLabel.Second? {
        switch copy?.status {
        case "reading": .progress(copy?.progressPercent ?? 0)
        case "finished": copy?.rating.map(ShelfLabel.Second.stars) ?? .text("You finished it")
        case "did_not_finish": .text("You put it down")
        default: nil
        }
    }

    /// A book the club is reading. `files` is what you have of it here; `canBorrow`, whether a
    /// clubmate has a copy free.
    static func clubReadLabel(_ title: String, mine: Copy?, files: Editions = Editions(), canBorrow: Bool = false) -> ShelfLabel {
        ShelfLabel(title: title, second: yours(mine) ?? .text(files != Editions() ? files.openText : canBorrow ? "Borrow" : "Get a copy"))
    }

    /// A free book: your place, else who in the club is reading it (by name), else how it opens.
    static func freeBookLabel(_ title: String, mine: Copy?, readers: [String], editions: Editions) -> ShelfLabel {
        let others = switch readers.count {
        case 0: editions.openText
        case 1: "\(Words.firstName(readers[0])) is reading"
        default: "\(readers.count) reading it"
        }
        return ShelfLabel(title: title, second: yours(mine) ?? .text(others))
    }

    // MARK: Who is where

    /// Everyone with a place in this book, furthest first: "In the club".
    static func places(in bookId: UUID, _ copies: [Copy]) -> [Copy] {
        func rank(_ c: Copy) -> Double { c.status == "finished" ? 101 : c.progressPercent }
        return copies.filter { $0.bookId == bookId && ["reading", "finished"].contains($0.status) }.sorted { rank($0) > rank($1) }
    }

    /// "71%", or "Finished".
    static func placeText(_ copy: Copy) -> String {
        copy.status == "finished" ? "Finished" : Percent.text(copy.progressPercent)
    }

    /// "You're at 42%", beside the author; nil when you haven't started.
    static func yourPlaceText(_ copy: Copy?) -> String? {
        switch copy?.status {
        case "reading": "You're at \(Percent.text(copy?.progressPercent ?? 0))"
        case "finished": "You finished it"
        default: nil
        }
    }
}
