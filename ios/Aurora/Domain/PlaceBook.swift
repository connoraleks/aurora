import Foundation

// The places a reader's own book files can be: their iCloud, a folder in Files, their home
// server, their Dropbox, their own computer with Book Worms at home on it. And one that isn't
// theirs: their clubmates' books. Whatever the place, the app treats a book in it the same way, so
// the rules are here once and `BookPlace` (Library) is all a new place has to be. Pure logic, so it can be tested;
// `BookPlaces` carries it out.
//
// What a place holds, its address and its sign-in stay on this device. Nothing here is ever sent
// to our servers, and a book's page only says "you have this one" because the phone worked it out.
// The exception is a computer that lends to a club (`BookLending`): the database knows its address
// and the books its owner chose to share, and still never a file.

enum PlaceKind: String, Codable, CaseIterable, Sendable {
    case iCloud = "icloud"
    case folder
    case homeServer = "server"
    case dropbox
    /// The reader's own, with Book Worms at home on it (`MyComputer`).
    case computer
    /// A clubmate's, read from their computer (`OpenCopy`) or here for some days (`LoanPlace`).
    case loan

    /// Whether what comes from here belongs here: its download can be taken off the device and
    /// fetched again, books you track join them by themselves, and it isn't copied to iCloud. A
    /// folder's books are copied in for good, because the drive they came from may never be back.
    var keepsItsBooks: Bool { self != .iCloud && self != .folder }

    var symbol: String {
        switch self {
        case .iCloud: "icloud"
        case .folder: "folder"
        case .homeServer: "server.rack"
        case .dropbox: "shippingbox"
        case .computer: "desktopcomputer"
        case .loan: "person.2"
        }
    }

    /// "In your iCloud", "On your home server": where a book is, on its row.
    var within: String {
        switch self {
        case .homeServer, .computer: "On \(yours)"
        case .loan: "Borrowed"
        case .iCloud, .folder, .dropbox: "In \(yours)"
        }
    }

    /// "Downloading from your home server…"
    var yours: String {
        switch self {
        case .iCloud: "your iCloud"
        case .folder: "your folder"
        case .homeServer: "your home server"
        case .dropbox: "your Dropbox"
        case .computer: "your computer"
        case .loan: "its owner's computer"
        }
    }
}

/// Which place: one iCloud, and any number of the others.
struct PlaceKey: Hashable, Identifiable, Sendable {
    let kind: PlaceKind
    let id: UUID

    /// There is one iCloud.
    static let iCloud = PlaceKey(kind: .iCloud, id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)))

    /// Everything borrowed is in one: `inside` is the file its owner shares.
    static let loans = PlaceKey(kind: .loan, id: iCloud.id)

    /// Where a book is, as `LocalBook.sourceKey` keeps it: "server:<id>/<book>". A folder's has no
    /// word in front, as they were written before there were other places.
    func ref(_ inside: String) -> String {
        "\(kind == .folder ? "" : "\(kind.rawValue):")\(id.uuidString)/\(inside)"
    }

    /// The place in a `sourceKey`, and what the book is called there.
    static func parse(_ ref: String) -> (key: PlaceKey, inside: String)? {
        guard let slash = ref.firstIndex(of: "/") else { return nil }
        var front = ref[..<slash]
        var kind = PlaceKind.folder
        if let colon = front.firstIndex(of: ":") {
            guard let named = PlaceKind(rawValue: String(front[..<colon])) else { return nil }
            kind = named
            front = front[front.index(after: colon)...]
        }
        guard let id = UUID(uuidString: String(front)) else { return nil }
        return (PlaceKey(kind: kind, id: id), String(ref[ref.index(after: slash)...]))
    }
}

/// A book in one of the reader's places, whether or not this device has it.
struct PlaceBook: Identifiable, Hashable, Codable, Sendable {
    enum Format: String, Codable, Sendable { case ebook, comic, audiobook }

    /// `PlaceKey.ref`: what `LocalBook.sourceKey` says once it has been brought here.
    let id: String
    var title: String
    var authors: [String] = []
    var isbn13: String?
    var format: Format
    /// 0 when the place doesn't say.
    var size: Int64 = 0
    /// An audiobook's length.
    var seconds: Double?
    var narrators: [String] = []
    /// The place says what the book is (a server's catalog), rather than a file's name.
    var isCataloged = false
    /// False while a folder's own service (iCloud Drive, say) still has to fetch it.
    var isAtHand = true

    var key: PlaceKey? { PlaceKey.parse(id)?.key }
    /// What it's called in its place: a path, or a server's own id.
    var inside: String { PlaceKey.parse(id)?.inside ?? id }
}

/// Whether a place can be read from now.
enum PlaceReach: Equatable, Sendable {
    /// Not asked yet.
    case unknown
    case ready
    case away(PlaceTrouble)

    var trouble: PlaceTrouble? { if case .away(let why) = self { why } else { nil } }
}

enum PlaceTrouble: Equatable, Sendable {
    /// Off, or not on this network.
    case notAnswering
    /// It wants the reader to sign in again.
    case signedOut
    /// A folder that was moved or deleted, or whose drive isn't plugged in.
    case missing

    /// One or two words, for the place's row.
    func brief(_ kind: PlaceKind) -> String {
        switch self {
        case .notAnswering: "Not answering"
        case .signedOut: kind == .iCloud ? "Not available" : "Sign in again"
        case .missing: "Can't be opened"
        }
    }

    /// What happened and what to do, for the place's own page and a book that has to download.
    func explained(_ kind: PlaceKind) -> String {
        switch (self, kind) {
        case (.notAnswering, .homeServer): "Your home server isn't answering. Is the computer on, and are you on the same Wi-Fi?"
        case (.notAnswering, .dropbox): "Dropbox isn't answering. Check your connection and try again."
        case (.notAnswering, .computer): "Your computer isn't answering. Is it on, and is Book Worms at home running?"
        case (.notAnswering, .loan): "The computer this book is on isn't answering. It has to be on for you to read it. Try again later."
        case (.notAnswering, _): "It isn't answering. Check your connection and try again."
        case (.signedOut, .iCloud): "iCloud isn't available right now. In the Settings app, sign in to iCloud and turn on iCloud Drive for Book Worms."
        case (.signedOut, .computer): "This computer was disconnected. Add it again to use the books on it."
        case (.signedOut, _): "Your sign-in to \(kind.yours) ran out. Sign in again to download from it."
        case (.missing, _): "Book Worms can't open this folder. If it's on a drive or another computer, connect that first. If it was moved, disconnect it and choose it again."
        }
    }
}

extension PlaceBook {
    /// What the library knows of a book, for when its place hasn't answered yet.
    init(_ book: LocalBook, ref: String) {
        self.init(id: ref, title: book.title, authors: book.authors, isbn13: book.isbn13,
                  format: book.isAudio ? .audiobook : book.isComic ? .comic : .ebook,
                  seconds: book.audio?.totalSeconds, narrators: book.audio?.narrators ?? [], isCataloged: true)
    }
}

extension LocalBook {
    /// The place this book's file is kept in and can be fetched from again, other than iCloud.
    var home: PlaceKey? {
        guard cloudPath == nil, let key = sourceKey.flatMap(PlaceKey.parse)?.key, key.kind.keepsItsBooks else { return nil }
        return key
    }

    /// A book in one of the reader's places that this device doesn't have yet (see `isAway`).
    init(away book: PlaceBook, now: Date = Date()) {
        let comicName = book.format == .comic ? ComicName(parsing: book.title) : nil
        self.init(id: UUID(), fileName: "", title: book.title, authors: book.authors, isbn13: book.isbn13, addedAt: now)
        sourceKey = book.id
        awaitsDownload = true
        switch book.format {
        case .ebook:
            break
        case .comic:
            comic = LocalComic(pageCount: 0, format: "zip", series: comicName?.series, number: comicName?.number,
                               volume: comicName?.volume, year: comicName?.year)
        case .audiobook:
            // One stretch as long as the book, so its length shows before its files are here.
            audio = LocalAudio(tracks: [AudioTrack(fileName: "", seconds: book.seconds ?? 0)], chapters: [],
                               narrators: book.narrators.isEmpty ? nil : book.narrators)
        }
    }
}

enum PlaceShelf {
    /// A book in a place that surely is one the reader tracks.
    struct Join: Equatable {
        let book: PlaceBook
        let entryId: UUID
    }

    /// The books a place has that the reader tracks and has no file for yet: these join the book
    /// they are, so "Read" and "Listen" are on its page without looking for the file first.
    /// `FileMatch` decides, as for a file opened from another app.
    /// - Parameter declined: books the reader took out of their files.
    static func joins(_ books: [PlaceBook], entries: [ShelfEntry], library: [LocalBook], declined: Set<String>) -> [Join] {
        let known = Set(library.compactMap(\.sourceKey)).union(declined)
        let waiting = books.filter { $0.isCataloged && !known.contains($0.id) }
        guard !waiting.isEmpty, !entries.isEmpty else { return [] }

        // A server can list thousands: only entries with the same title or ISBN are compared.
        var byTitle: [String: [ShelfEntry]] = [:]
        var byISBN: [String: [ShelfEntry]] = [:]
        for entry in entries {
            var titles = [entry.book.title]
            if let subtitle = entry.book.subtitle, !subtitle.isEmpty { titles.append("\(entry.book.title): \(subtitle)") }
            for words in Set(titles.map { FileMatch.titleKey($0).words }) where !words.isEmpty { byTitle[words, default: []].append(entry) }
            if let isbn = entry.book.isbn13 { byISBN[isbn, default: []].append(entry) }
        }

        var taken: [Bool: Set<UUID>] = [:]
        for isAudio in [true, false] {
            taken[isAudio] = Set(library.filter { $0.isAudio == isAudio && !$0.isBorrowed }.compactMap(\.shelfEntryId))
        }
        var joins: [Join] = []
        for book in waiting {
            var candidates = byTitle[FileMatch.titleKey(book.title).words] ?? []
            for entry in book.isbn13.flatMap({ byISBN[$0] }) ?? [] where !candidates.contains(where: { $0.id == entry.id }) { candidates.append(entry) }
            let isAudio = book.format == .audiobook
            guard !candidates.isEmpty,
                  let entry = FileMatch.entry(for: LocalBook(away: book), in: candidates, taken: taken[isAudio] ?? []) else { continue }
            taken[isAudio, default: []].insert(entry.id)
            joins.append(Join(book: book, entryId: entry.id))
        }
        return joins
    }

    /// Books that joined and were never downloaded, whose place no longer has them. Call only with
    /// a place's whole list.
    static func gone(from key: PlaceKey, listed: [PlaceBook], library: [LocalBook]) -> [UUID] {
        let there = Set(listed.map(\.id))
        return library.filter { $0.isAway && $0.home == key && !there.contains($0.sourceKey ?? "") }.map(\.id)
    }

    /// Other places' offers for a book that has a real file now: one of each kind is enough.
    static func replaced(by file: LocalBook, in library: [LocalBook]) -> [UUID] {
        guard let entryId = file.shelfEntryId, !file.isAway else { return [] }
        return library.filter { $0.id != file.id && $0.shelfEntryId == entryId && $0.isAudio == file.isAudio && $0.isOffer }.map(\.id)
    }

    /// "24 ebooks and comics", "61 audiobooks", "85 books": what is in a place.
    static func count(_ books: [PlaceBook]) -> String {
        let audio = books.filter { $0.format == .audiobook }.count
        let comics = books.filter { $0.format == .comic }.count
        let ebooks = books.count - audio - comics
        func some(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }
        if books.isEmpty { return "No books yet" }
        if audio == books.count { return some(audio, "audiobook") }
        if comics == books.count { return some(comics, "comic") }
        if ebooks == books.count { return some(ebooks, "ebook") }
        return audio == 0 ? "\(books.count) ebooks and comics" : some(books.count, "book")
    }

    /// The books whose title, author or narrator has all these words.
    static func search(_ books: [PlaceBook], for text: String) -> [PlaceBook] {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return books }
        return books.filter { book in
            let said = ([book.title] + book.authors + book.narrators).joined(separator: " ")
            return words.allSatisfy { said.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}

extension LocalBook {
    /// This is the same book: what the other row was tied to goes over to it.
    mutating func takeLink(of other: LocalBook) {
        shelfEntryId = other.shelfEntryId
        auroraBookId = other.auroraBookId
        lastSyncedPercent = other.lastSyncedPercent
        lastSyncedAt = other.lastSyncedAt
        lastNotedShelfPercent = other.lastNotedShelfPercent
        pendingShelfPercent = other.pendingShelfPercent
        pendingShelfAt = other.pendingShelfAt
    }

    /// A place has it and it joined the book it is by itself; it was never downloaded or opened.
    /// A real file may take its spot.
    var isOffer: Bool { isAway && home != nil && !isBorrowed && lastOpenedAt == nil }
}
