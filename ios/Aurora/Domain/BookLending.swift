import Foundation

// Lending book files in a club, from a member's own computer. The database counts the copies and
// says who may open what (supabase/migrations/20270405000200_book_file_lending.sql); this is what
// the phone makes of it: the words, whether a book may be opened with no connection, and which
// iCloud books the computer is still missing. Pure logic, so it can be tested; `BookLendingStore`
// and `OpenCopy` carry it out.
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

    /// Somebody who has a copy: open right now, or on their phone until a day.
    struct Reader: Codable, Equatable, Hashable {
        /// Neither when one of you blocked the other.
        let userId: UUID?
        let name: String?
        let offlineUntil: String?
        /// Its owner asked for it back.
        let isWanted: Bool

        enum CodingKeys: String, CodingKey {
            case name
            case userId = "user_id"
            case offlineUntil = "offline_until"
            case isWanted = "wanted"
        }
    }

    /// A clubmate's book you have offline, on one of your devices.
    struct Offline: Codable, Equatable {
        let fileId: UUID
        let phone: UUID
        let until: String
        /// False once it was asked for back, or the club stopped lending it.
        var keep: Bool

        enum CodingKeys: String, CodingKey {
            case phone, until, keep
            case fileId = "file_id"
        }

        var end: Date { Timestamp.date(until) ?? .distantPast }
    }

    /// One of your books that a club may open.
    struct Lent: Codable, Equatable {
        let fileId: UUID
        let bookId: UUID
        let format: Format
        let copies: Int
        let readers: [Reader]

        enum CodingKeys: String, CodingKey {
            case format, copies, readers
            case fileId = "file_id"
            case bookId = "book_id"
        }
    }

    /// `my_book_lending()`.
    struct Mine: Codable, Equatable {
        /// One of your clubs lends books.
        var canLend = false
        var computers: [Computer] = []
        var offline: [Offline] = []
        var lent: [Lent] = []

        enum CodingKeys: String, CodingKey {
            case offline, lent
            case canLend = "can_lend"
            case computers = "servers"
        }
    }

    /// Lets this phone in to one computer for an hour.
    struct Ticket: Decodable, Equatable, Sendable {
        let ticket: String
        let address: String?
    }

    /// What the database says when a book is opened, or is still open: a copy is yours, or why not.
    struct Answer: Decodable, Equatable {
        enum Why: String, Decodable, Equatable {
            /// Its owner opened it, or wants it back.
            case owner
            /// You have it on another of your devices.
            case otherPhone = "other_phone"
            /// Every copy is open or offline, for a clubmate.
            case inUse = "in_use"
            /// Every copy is on somebody's phone with your own yes.
            case offline
            case notShared = "not_shared"
            /// The owner didn't say yes to taking it offline, or that was too long ago.
            case notAllowed = "not_allowed"
        }

        let isOpen: Bool
        /// Nil for a book of your own, which is here.
        var wayIn: Ticket?
        var why: Why?
        var readers: [Reader]?

        enum CodingKeys: String, CodingKey {
            case why, readers
            case isOpen = "open"
            case wayIn = "way_in"
        }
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

    /// "Can I borrow this for 3 days?"
    struct Request: Decodable, Equatable, Identifiable {
        let id: UUID
        let userId: UUID
        let name: String
        let days: Int

        enum CodingKeys: String, CodingKey {
            case id, name, days
            case userId = "user_id"
        }
    }

    /// What you asked a book's owner, and their answer.
    struct MyRequest: Decodable, Equatable {
        enum Status: String, Decodable { case asked, allowed, declined }
        let days: Int
        let status: Status
    }

    struct File: Decodable, Identifiable {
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
        let readers: [Reader]
        let myRequest: MyRequest?
        /// Who is waiting for an answer. Only its owner is told.
        let requests: [Request]?
        let book: Book

        enum CodingKeys: String, CodingKey {
            case id, format, copies, free, readers, requests, book
            case ownerId = "owner_id"
            case myRequest = "my_request"
        }
    }

    static let maxCopies = 10
    /// How long a book can be asked for offline.
    static let offlineDays = [1, 3, 7]

    static let note = "One copy, one open book. It opens straight from its owner's computer and nothing is saved. If they open it themselves, yours closes."
    static let myNote = "One copy, one open book. You always get in: opening yours closes a clubmate's. Your computer has to be on for them to read."
    static let stopDetail = "Anyone reading it from you is closed, and saved copies go the next time that phone is online."
    static let offlineNote = "To read with no connection, ask for some days. It's saved in the app until they're over."
    static let shareNote = "Only share books you're allowed to lend. As many clubmates can have it open at once as you say here."

    static let removeDetail = "If it's saved here, it goes back to its owner. What you logged in your library stays, and you can open it again from your club's library."

    static func name(_ format: Format) -> String {
        switch format {
        case .ebook: "Ebook"
        case .comic: "Comic"
        case .audiobook: "Audiobook"
        }
    }

    static func daysText(_ days: Int) -> String { days == 1 ? "1 day" : "\(days) days" }

    /// "Sage has this open", "You have it offline until Jan 3".
    static func readerText(_ reader: Reader, me: UUID?) -> String {
        let who = reader.userId != nil && reader.userId == me ? "You have" : "\(reader.name ?? "Someone") has"
        guard let until = reader.offlineUntil else { return "\(who) this open" }
        return "\(who) it offline until \(Timestamp.short(until))\(reader.isWanted ? ", asked back" : "")"
    }

    /// The copy you have, if you have one.
    static func hasIt(_ file: File, me: UUID?) -> Reader? { me.flatMap { me in file.readers.first { $0.userId == me } } }

    /// How a copy stands: "Free to open", "1 of 2 copies free", "Sage has this open".
    static func copiesText(_ file: File, me: UUID?) -> String {
        if let mine = hasIt(file, me: me) { return readerText(mine, me: me) }
        if file.free > 0 { return file.copies == 1 ? "Free to open" : "\(file.free) of \(file.copies) copies free" }
        return file.readers.count == 1 ? readerText(file.readers[0], me: me) : "All \(file.copies) copies are in use"
    }

    /// The others who have one, when there are more copies than the line above can speak for.
    static func otherReaders(_ file: File, me: UUID?) -> [Reader] {
        file.ownerId == me || file.copies > 1 ? file.readers.filter { $0.userId == nil || $0.userId != me } : []
    }

    /// A clubmate has a copy of one of these that is free.
    static func canBorrow(_ files: [File], me: UUID?) -> Bool { files.contains { $0.free > 0 && $0.ownerId != me } }

    /// On the shelf's edge: the copy you have, a question waiting for you, else whether you can open one.
    static func label(_ files: [File], me: UUID?) -> String {
        if let until = files.compactMap({ hasIt($0, me: me)?.offlineUntil }).first { return "Yours until \(Timestamp.short(until))" }
        let waiting = files.reduce(0) { $0 + ($1.requests?.count ?? 0) }
        if waiting > 0 { return waiting == 1 ? "1 request" : "\(waiting) requests" }
        if canBorrow(files, me: me) { return "Borrow" }
        if files.contains(where: { $0.ownerId == me }) { return "You share this" }
        // Nobody has one just open, so none is free before the first of their days.
        let ends = files.map { file in file.readers.allSatisfy { $0.offlineUntil != nil } ? file.readers.compactMap(\.offlineUntil).min() : nil }
        if let first = ends.compactMap({ $0 }).min(), !ends.contains(nil) { return "Offline until \(Timestamp.short(first))" }
        return "In use"
    }

    /// "Leo asks to borrow this for 3 days, offline."
    static func requestText(_ name: String, days: Int) -> String { "\(name) asks to borrow this for \(daysText(days)), offline." }

    /// What a yes costs its owner, said before they answer.
    static func yesMeans(copies: Int, name: String) -> String {
        copies == 1
            ? "If you say yes, you can't open it yourself while \(name) has it."
            : "If you say yes, that copy is out while \(name) has it. If the others are too, you can't open it yourself."
    }

    /// Where your own question stands. Here it can be saved, so there is no need to say where.
    static func myRequestText(_ request: MyRequest, owner: String) -> String {
        switch request.status {
        case .asked: "You asked \(owner) for \(daysText(request.days)). Waiting for an answer."
        case .allowed: "\(owner) said yes to \(daysText(request.days)). They start when you save it, within a week."
        case .declined: "\(owner) said not this time. You can ask again tomorrow."
        }
    }

    /// The database's refusals, in words.
    static func explained(_ code: String) -> String? {
        let known: [(String, String)] = [
            ("lending_is_off", "Borrowing books is off for this club right now."),
            ("not_your_server", "That computer isn't connected any more. Add it again under Where your books live."),
            ("not_in_library", "Add this book to your library first, then share it."),
            ("book_is_private", "You keep this book private, so it can't be shared. You can change that on its page."),
            ("not_shared", "This book isn't shared with the club any more."),
            ("said_no", "The answer was not this time. You can ask again tomorrow."),
            ("too_many_servers", "You have five computers connected, which is the most. Disconnect one first."),
        ]
        return known.first { code.contains($0.0) }?.1
    }

    // MARK: - Opening one

    /// Why a book closed, or didn't open.
    enum Closed: Equatable {
        case why(Answer.Why, [Reader])
        /// Its days offline are over.
        case daysOver
        /// We couldn't be reached for so long that the copy may be somebody else's by now.
        case lost
        /// The computer's own trouble, in words.
        case trouble(String)
    }

    /// What a closed book says.
    static func closedText(_ closed: Closed, owner: String?, me: UUID? = nil) -> String {
        let owner = owner ?? "Its owner"
        switch closed {
        case .why(.owner, _): return "\(owner) opened this one, so it closed here. Your place is saved."
        case .why(.otherPhone, _): return "You have this open on another device, so it's closed here. Your place is saved."
        case .why(.notShared, _), .why(.notAllowed, _): return "This book isn't shared with you any more. Your place and notes are saved."
        case .why(.offline, let readers):
            guard readers.count == 1, let who = readers.first, let until = who.offlineUntil else { return "Your copies are all out, so it's closed here until one is back." }
            return "\(who.name ?? "Someone") has your copy offline until \(Timestamp.short(until)), so it's closed here until then."
        case .why(.inUse, let readers):
            return "\(readers.count == 1 ? readerText(readers[0], me: me) : "All the copies are in use"). Try again when it's free."
        case .daysOver: return "Your days with this book are over. Your place and notes are saved."
        case .lost: return "There was no connection for a while, so this closed. Your place is saved."
        case .trouble(let words): return words
        }
    }

    /// Your own book, as your clubs have it. Nil when you don't share this one.
    static func lent(_ book: LocalBook, _ mine: Mine) -> Lent? {
        guard !book.isBorrowed, let bookId = book.auroraBookId else { return nil }
        return mine.lent.first { $0.bookId == bookId && $0.format == book.format }
    }

    /// Every copy is on a clubmate's phone, going by what this one was last told: yours stays closed.
    static func isOut(_ lent: Lent, now: Date = Date()) -> Bool {
        lent.readers.filter { ($0.offlineUntil.flatMap(Timestamp.date) ?? .distantPast) > now }.count >= lent.copies
    }

    /// A borrowed book this device may open from its own copy, with a connection or without.
    static func offline(_ book: LocalBook, _ mine: Mine, phone: UUID, now: Date = Date()) -> Offline? {
        mine.offline.first { $0.fileId == book.borrowedFile && $0.phone == phone && $0.keep && $0.end > now }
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

    /// The clubmate's file this is, when it isn't yours (`BookLending.File.id`).
    var borrowedFile: UUID? {
        guard let (key, inside) = sourceKey.flatMap(PlaceKey.parse), key.kind == .loan else { return nil }
        return UUID(uuidString: inside)
    }

    var isBorrowed: Bool { borrowedFile != nil }
}
