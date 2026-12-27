import Foundation

// Lending book files in a club, from a member's own computer. The database counts the copies and
// says who may open what (supabase/migrations/20270405000200_book_file_lending.sql); this is what
// the phone makes of it: the words, whether a book may be opened now, and which iCloud books the
// computer is still missing. Pure logic, so it can be tested; `BookLendingStore` carries it out.
//
// The website says the same things (src/domain/book-lending.ts).

enum BookLending {
    typealias Format = PlaceBook.Format

    /// One of your own computers, with Book Worms at home on it.
    struct Computer: Codable, Equatable, Identifiable {
        let id: UUID
        let name: String
        /// Phones away from its Wi-Fi can reach it.
        let reachesOut: Bool

        enum CodingKeys: String, CodingKey {
            case id, name
            case reachesOut = "reaches_out"
        }
    }

    /// A book you borrowed.
    struct Loan: Codable, Equatable, Identifiable {
        let id: UUID
        let bookId: UUID
        let format: Format
        let title: String
        let authors: [String]
        let ownerName: String
        let dueAt: String
        /// False once it was asked for back or returned, or the club stopped lending it.
        var isOpen: Bool

        enum CodingKeys: String, CodingKey {
            case id, format, title, authors
            case bookId = "book_id"
            case ownerName = "owner_name"
            case dueAt = "due_at"
            case isOpen = "open"
        }

        func isOver(_ now: Date) -> Bool { !isOpen || (Timestamp.date(dueAt) ?? .distantPast) <= now }
    }

    /// One of your books that a club may borrow.
    struct Lent: Codable, Equatable {
        let bookId: UUID
        let format: Format
        let copies: Int
        /// Copies that may be on somebody's phone.
        let out: Int
        /// When the first of them has to be back.
        let backBy: String?
        let loans: [Borrower]

        enum CodingKeys: String, CodingKey {
            case format, copies, out, loans
            case bookId = "book_id"
            case backBy = "back_by"
        }
    }

    /// `my_book_lending()`.
    struct Mine: Codable, Equatable {
        /// One of your clubs lends books.
        var canLend = false
        var computers: [Computer] = []
        var loans: [Loan] = []
        var lent: [Lent] = []

        enum CodingKeys: String, CodingKey {
            case loans, lent
            case canLend = "can_lend"
            case computers = "servers"
        }
    }

    /// Lets this phone in to one computer for an hour.
    struct Ticket: Decodable, Equatable {
        let ticket: String
        let address: String?
    }

    // MARK: - In a club's library

    /// `club_book_files()`: the club's books to borrow.
    struct ClubFiles: Decodable {
        var canLend = false
        var files: [File] = []

        enum CodingKeys: String, CodingKey {
            case files
            case canLend = "can_lend"
        }
    }

    /// Somebody who has one of your copies.
    struct Borrower: Codable, Equatable, Identifiable {
        let id: UUID
        let userId: UUID
        let name: String
        let dueAt: String
        let isRecalled: Bool

        enum CodingKeys: String, CodingKey {
            case id, name
            case userId = "user_id"
            case dueAt = "due_at"
            case isRecalled = "recalled"
        }

        /// "Until Jan 17", "Asked back, by Jan 17".
        var text: String { "\(isRecalled ? "Asked back, by" : "Until") \(Timestamp.short(dueAt))" }
    }

    struct File: Decodable, Identifiable {
        struct MyLoan: Decodable, Equatable {
            let id: UUID
            let dueAt: String
            let isOpen: Bool

            enum CodingKeys: String, CodingKey {
                case id
                case dueAt = "due_at"
                case isOpen = "open"
            }
        }

        struct Book: Decodable {
            let id: UUID
            let title: String
            let authors: [String]
            let publishedYear: Int?
            let coverUrl: String?

            enum CodingKeys: String, CodingKey {
                case id, title, authors
                case publishedYear = "published_year"
                case coverUrl = "cover_url"
            }

            var summary: BookSummary { BookSummary(id: id, title: title, authors: authors, coverUrl: coverUrl) }
        }

        let id: UUID
        let format: Format
        let copies: Int
        let free: Int
        let ownerId: UUID
        let backBy: String?
        let myLoan: MyLoan?
        /// Who has one. Only its owner is told.
        let loans: [Borrower]?
        let book: Book

        enum CodingKeys: String, CodingKey {
            case id, format, copies, free, loans, book
            case ownerId = "owner_id"
            case backBy = "back_by"
            case myLoan = "my_loan"
        }
    }

    static let maxCopies = 10
    static let days = 21

    static let note = "Each copy goes to one person at a time, for up to three weeks. The file comes straight from its owner's computer. Book Worms never has it."
    static let shareNote = "Only share books you're allowed to lend. Your club can borrow as many at once as you say here. While they're all out, yours waits too."

    static func name(_ format: Format) -> String {
        switch format {
        case .ebook: "Ebook"
        case .comic: "Comic"
        case .audiobook: "Audiobook"
        }
    }

    /// "1 of 2 copies free", "Out until Jan 17".
    static func copiesText(_ file: File) -> String { copiesText(copies: file.copies, free: file.free, backBy: file.backBy) }

    static func copiesText(copies: Int, free: Int, backBy: String?) -> String {
        if free > 0 { return copies == 1 ? "1 copy, free now" : "\(free) of \(copies) copies free" }
        if let backBy { return "\(copies == 1 ? "Out" : "All \(copies) out") until \(Timestamp.short(backBy))" }
        // None is with a clubmate, so its owner is reading the last one. Said without saying so:
        // they may keep what they read to themselves.
        return "With its owner"
    }

    /// The end of "Yours · …" on your own.
    static func myCopiesText(copies: Int, free: Int, backBy: String?) -> String {
        free == 0 && backBy == nil ? "with you while you read it" : copiesText(copies: copies, free: free, backBy: backBy)
    }

    /// A clubmate has a copy of one of these that is free.
    static func canBorrow(_ files: [File], me: UUID?) -> Bool { files.contains { $0.free > 0 && $0.ownerId != me && $0.myLoan == nil } }

    /// On the shelf's edge: your loan, else whether you can have one.
    static func label(_ files: [File], me: UUID?) -> String {
        if let loan = files.compactMap(\.myLoan).first(where: \.isOpen) { return "Yours until \(Timestamp.short(loan.dueAt))" }
        if canBorrow(files, me: me) { return "Borrow" }
        if let mine = files.first(where: { $0.ownerId == me }) {
            let out = mine.loans?.count ?? 0
            return out > 0 ? "Yours, \(out) out" : "You share this"
        }
        if let back = files.compactMap(\.backBy).min() { return "Out until \(Timestamp.short(back))" }
        return "With its owner"
    }

    /// The database's refusals, in words.
    static func explained(_ code: String) -> String? {
        let known: [(String, String)] = [
            ("lending_is_off", "Borrowing books is off for this club right now."),
            ("not_your_server", "That computer isn't connected any more. Add it again under Where your books live."),
            ("not_in_library", "Add this book to your library first, then share it."),
            ("book_is_private", "You keep this book private, so it can't be shared. You can change that on its page."),
            ("not_shared", "This book isn't shared with the club any more."),
            ("your_own", "This is your own copy."),
            ("going_back", "You're still giving this one back. Open Book Worms on the other iPhone or iPad you read it on, then try again."),
            ("too_many_loans", "You have five borrowed books, which is the most at once. Return one first."),
            ("all_out", "Someone just took the last copy. Try again when one is back."),
            ("too_many_servers", "You have five computers connected, which is the most. Disconnect one first."),
        ]
        return known.first { code.contains($0.0) }?.1
    }

    // MARK: - Whether a book may be opened

    enum Hold: Equatable {
        /// A borrowed book whose time is up, or that was asked for back.
        case returned
        /// Your own, while every copy you share is with somebody else.
        case lentOut([Borrower])
    }

    /// Why this file stays closed, going by what the phone was last told. A loan's last day counts
    /// with no connection too.
    static func hold(_ book: LocalBook, _ mine: Mine, now: Date = Date()) -> Hold? {
        if let id = book.loanId {
            guard let loan = mine.loans.first(where: { $0.id == id }), !loan.isOver(now) else { return .returned }
            return nil
        }
        guard let bookId = book.auroraBookId,
              let lent = mine.lent.first(where: { $0.bookId == bookId && $0.format == book.format }),
              lent.out > 0, lent.out >= lent.copies else { return nil }
        // Told a while ago, and one has to be back by now.
        if let day = lent.backBy.flatMap(Timestamp.date), day <= now { return nil }
        return .lentOut(lent.loans)
    }

    // MARK: - Sharing one

    /// The book in the reader's library that a file on their computer is: the one it is joined to
    /// already, there or in iCloud, or else the one it surely is. Nil to let them pick.
    static func entry(for book: PlaceBook, cloudName: String?, entries: [ShelfEntry], library: [LocalBook]) -> ShelfEntry? {
        let joined = library.first { $0.sourceKey == book.id && $0.isLinked }
            ?? cloudName.flatMap { name in library.first { $0.isLinked && $0.cloudPath.map(copyName) == name } }
        return joined.flatMap { file in entries.first { $0.id == file.shelfEntryId } } ?? FileMatch.entry(for: LocalBook(away: book), in: entries, taken: [])
    }

    // MARK: - iCloud books for the computer

    /// What a book from the reader's iCloud is called on the computer, which tidies a name the same
    /// way (home-server/lend.mjs).
    static func copyName(_ path: String) -> String {
        let plain = String(path.unicodeScalars.map { scalar -> Character in
            "/\\:*?\"<>|".unicodeScalars.contains(scalar) || scalar.properties.generalCategory == .control ? " " : Character(scalar)
        })
        let edges = CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines)
        var name = plain.trimmingCharacters(in: edges)
        // Counted as the computer counts, with its ending kept.
        while name.utf16.count > 180 { name.removeFirst() }
        name = name.trimmingCharacters(in: edges)
        return name
    }

    /// The iCloud books the computer doesn't have, smallest first so most of them are there soon.
    static func toCopy(_ files: [CloudFile], have: [String: Int64]) -> [CloudFile] {
        files.filter { $0.size > 0 && have[copyName($0.path)] != $0.size }.sorted { $0.size < $1.size }
    }
}

extension LocalBook {
    var format: PlaceBook.Format { isAudio ? .audiobook : isComic ? .comic : .ebook }

    /// The loan this file came with, when it is somebody else's.
    var loanId: UUID? {
        guard let (key, inside) = sourceKey.flatMap(PlaceKey.parse), key.kind == .loan else { return nil }
        return UUID(uuidString: inside)
    }

    var isBorrowed: Bool { loanId != nil }
}
