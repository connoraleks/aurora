import Foundation

// Lending book files in a club, from their owner's iCloud. Each member who shares a book adds one
// copy. The database says who may open what (supabase/migrations/20270405000200_book_file_lending.sql,
// 20270405000400_one_copy_each.sql); this is what the phone makes of it: the words, and whether a
// book may be opened with no connection. Pure logic, so it can be tested; `BookLendingStore` and
// `OpenCopy` carry it out.
//
// The website says the same things (src/domain/book-lending.ts).

enum BookLending {
    typealias Format = PlaceBook.Format

    /// Who has a copy: open right now, or on their phone until a day.
    struct Reader: Codable, Equatable, Hashable {
        /// Neither when you may not see what they read.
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
        /// What the copy in your iCloud is called. One that isn't here any more is deleted there.
        let cloudKey: UUID
        let bookId: UUID
        let format: Format
        let readers: [Reader]

        enum CodingKeys: String, CodingKey {
            case format, readers
            case fileId = "file_id"
            case cloudKey = "cloud_key"
            case bookId = "book_id"
        }
    }

    /// `my_book_lending()`.
    struct Mine: Codable, Equatable {
        /// One of your clubs lends books.
        var canLend = false
        var offline: [Offline] = []
        var lent: [Lent] = []

        enum CodingKeys: String, CodingKey {
            case offline, lent
            case canLend = "can_lend"
        }
    }

    /// `my_shared_books()`: a book of yours that a club may open, for Settings.
    struct SharedBook: Decodable, Equatable, Identifiable {
        /// Why no club can open it right now.
        enum Pause: String, Decodable {
            /// You keep it private.
            case `private`
            /// Lending is off.
            case off
        }

        let id: UUID
        let title: String
        let format: Format
        let clubs: [String]
        let paused: Pause?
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
            /// Your copy is on somebody's phone with your own yes, and no other is free.
            case offline
            case notShared = "not_shared"
            /// The owner didn't say yes to taking it offline, or that was too long ago.
            case notAllowed = "not_allowed"
        }

        let isOpen: Bool
        /// Where it is in its owner's iCloud. Nil for a book of your own, which is here.
        var address: URL?
        /// Which copy it is: another member's when the one asked for wasn't free.
        var fileId: UUID?
        /// Whose. Nil for your own.
        var owner: String?
        var why: Why?
        var readers: [Reader]?

        enum CodingKeys: String, CodingKey {
            case why, readers, owner
            case isOpen = "open"
            case address = "url"
            case fileId = "file_id"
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

    /// A member's book the club may open: one copy. The others' of the same book are files of their
    /// own (`copies`).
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
        /// Nobody has it.
        let free: Bool
        let ownerId: UUID
        let readers: [Reader]
        let myRequest: MyRequest?
        /// Who is waiting for an answer. Only its owner is told.
        let requests: [Request]?
        let book: Book

        enum CodingKeys: String, CodingKey {
            case id, format, free, readers, requests, book
            case ownerId = "owner_id"
            case myRequest = "my_request"
        }
    }

    /// A book in one format, as a club has it: a copy from each member who shares it.
    struct Copies: Identifiable {
        let format: Format
        /// Newest first, but the copy you have before the others.
        let files: [File]
        /// Yours, when you are one of them.
        let mine: File?
        var free: Int { files.count(where: \.free) }
        var id: Format { format }
    }

    /// How long a book can be asked for offline.
    static let offlineDays = [1, 3, 7]

    static let note = "Each member who shares this adds a copy, and one copy is one open book. It opens straight from its owner's iCloud and isn't kept on your device. If they open it themselves, yours closes."
    static let myNote = "Each member who shares this adds a copy, and one copy is one open book. You always get in: opening yours closes whoever is reading it."
    static let stopDetail = "Anyone reading it from you is closed, and saved copies go the next time that phone is online."
    static let shareNote = "Only share books you're allowed to lend. Each member who shares it adds a copy, and one copy is one open book. Yours goes to your iCloud and takes as much room there as the book does. It's deleted when you stop sharing."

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

    /// A book's files put together by format, the one you have first.
    static func copies(_ files: [File], me: UUID?) -> [Copies] {
        let sorted = files.filter { hasIt($0, me: me) != nil } + files.filter { hasIt($0, me: me) == nil }
        var seen = Set<Format>()
        return sorted.map(\.format).filter { seen.insert($0).inserted }.map { format in
            let all = sorted.filter { $0.format == format }
            return Copies(format: format, files: all, mine: all.first { me != nil && $0.ownerId == me })
        }
    }

    /// How a book stands: "Free to open", "1 of 2 copies free", "Sage has this open".
    static func copiesText(_ copies: Copies, me: UUID?) -> String {
        let files = copies.files, free = copies.free
        if let mine = files.lazy.compactMap({ hasIt($0, me: me) }).first { return readerText(mine, me: me) }
        if files.count > 1 { return free > 0 ? "\(free) of \(files.count) copies free" : "All \(files.count) copies are in use" }
        return files.first?.readers.first.map { readerText($0, me: me) } ?? "Free to open"
    }

    /// Whose copies they are: "Yours", "From Ana", "From you and Ana", "From Ana, Leo and 2 more".
    static func ownersText(_ copies: Copies, name: (UUID) -> String) -> String {
        if copies.mine != nil, copies.files.count == 1 { return "Yours" }
        let others = copies.files.filter { $0.id != copies.mine?.id }.map { name($0.ownerId) }
        return "From \(Words.listedShort((copies.mine == nil ? [] : ["you"]) + others))"
    }

    /// The others who have one, when the line above can't speak for them, with the copy each has.
    static func otherReaders(_ copies: Copies, me: UUID?) -> [(file: File, reader: Reader)] {
        guard copies.mine != nil || copies.files.count > 1 else { return [] }
        return copies.files.flatMap { file in file.readers.filter { $0.userId == nil || $0.userId != me }.map { (file, $0) } }
    }

    /// Whose copy opens: the one you have, or a free one. Nil while there is none.
    static func copyToOpen(_ copies: Copies, me: UUID?) -> File? {
        copies.files.first { hasIt($0, me: me) != nil } ?? copies.files.first(where: \.free)
    }

    /// Whose yes to ask for: one owner's, for the copy that goes offline. The copy you have
    /// offline, then whoever you asked already, the one you have open, and one that is free. Somebody
    /// who said no comes last.
    static func copyToAskFor(_ files: [File], me: UUID?) -> File? {
        func rank(_ file: File) -> Int {
            let have = hasIt(file, me: me)
            if have?.offlineUntil != nil { return 0 }
            if let request = file.myRequest { return request.status == .declined ? 5 : 1 }
            return have != nil ? 2 : file.free ? 3 : 4
        }
        return files.min { rank($0) < rank($1) }
    }

    /// Said before you ask, with whose copy it would be.
    static func offlineNote(_ owner: String) -> String { "To read with no connection, ask \(owner) for some days. It's saved in the app until they're over." }

    /// A clubmate has a copy of one of these that is free. Not when you share it yourself: you have it.
    static func canBorrow(_ files: [File], me: UUID?) -> Bool { copies(files, me: me).contains { $0.mine == nil && $0.free > 0 } }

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
            : "If you say yes, your copy is out while \(name) has it. You can open it only when somebody else's is free."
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
            ("not_in_library", "Add this book to your library first, then share it."),
            ("book_is_private", "You keep this book private, so it can't be shared. You can change that on its page."),
            ("not_shared", "This book isn't shared with the club any more."),
            ("said_no", "The answer was not this time. You can ask again tomorrow."),
        ]
        return known.first { code.contains($0.0) }?.1
    }

    /// Under a book in "Books you share": "Ebook · Early Birds, Night Owls".
    static func sharedText(_ book: SharedBook) -> String { "\(name(book.format)) · \(book.clubs.joined(separator: ", "))" }

    /// Why nobody can open one of them right now.
    static func pausedText(_ paused: SharedBook.Pause) -> String {
        switch paused {
        case .private: "Nobody can open it while you keep it private."
        case .off: "Borrowing is off right now, so nobody can open it."
        }
    }

    // MARK: - Opening one

    /// Why a book closed, or didn't open.
    enum Closed: Equatable {
        case why(Answer.Why, [Reader])
        /// Its days offline are over.
        case daysOver
        /// We couldn't be reached for so long that the copy may be somebody else's by now.
        case lost
        /// What iCloud had against it, in words.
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
            guard readers.count == 1, let who = readers.first, let until = who.offlineUntil else { return "Your copy is out, so it's closed here until it's back." }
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

    /// It is on a clubmate's phone, going by what this one was last told: the database has to say
    /// whether another member's copy is free.
    static func isOut(_ lent: Lent, now: Date = Date()) -> Bool {
        lent.readers.contains { ($0.offlineUntil.flatMap(Timestamp.date) ?? .distantPast) > now }
    }

    /// A borrowed book this device may open from its own copy, with a connection or without.
    static func offline(_ book: LocalBook, _ mine: Mine, phone: UUID, now: Date = Date()) -> Offline? {
        mine.offline.first { $0.fileId == book.borrowedFile && $0.phone == phone && $0.keep && $0.end > now }
    }

    // MARK: - Sharing one

    /// A book of yours on its way to your iCloud, for a club to borrow.
    struct Sharing: Codable, Equatable, Identifiable {
        let id: UUID
        /// What the copy in iCloud is called.
        let key: UUID
        /// `LocalBook.id`.
        let file: UUID
        let title: String
        let clubId: UUID
        let bookId: UUID
        let format: Format
    }

    /// How a book on its way stands.
    static func sharingText(_ part: Double?, stuck: String?) -> String {
        if let stuck { return stuck }
        guard let part, part > 0 else { return "Getting ready…" }
        return part < 1 ? "Going to your iCloud, \(Percent.whole(part * 100))%" : "Almost there…"
    }

    /// The book in your library that a file is: the one it is joined to, or else the one it surely
    /// is. Nil to let you pick.
    static func entry(for book: LocalBook, entries: [ShelfEntry]) -> ShelfEntry? {
        entries.first { $0.id == book.shelfEntryId } ?? FileMatch.entry(for: book, in: entries, taken: [])
    }

    /// The files that can be shared: your own, by title.
    static func shareable(_ library: [LocalBook], query: String) -> [LocalBook] {
        let words = query.split(separator: " ")
        return library.filter { book in
            !book.isBorrowed && words.allSatisfy { word in ([book.title] + book.authors).contains { $0.localizedStandardContains(word) } }
        }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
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

    /// It opens as this member's copy now, and `owner`'s name is on it.
    mutating func borrows(_ file: UUID, from owner: String?) {
        if let owner { lentBy = owner }
        guard borrowedFile != file else { return }
        sourceKey = PlaceKey.loans.ref(file.uuidString)
        // Another file of the same book: it opens as far in as the last one was (`percent`), and what
        // is known of an audiobook's files is read again.
        lastLocatorJSON = nil
        audio?.tracks = []
        audio?.chapters = []
        audio?.map = nil
    }
}
