import Foundation

// Your ebooks and comics in your own iCloud. The files sit in the app's folder in iCloud Drive,
// where you can see and add to them yourself; the app reads from a copy on the device, so
// nothing changes for a reader, and switching iCloud off loses nothing. Pure logic, so it can
// be tested; `CloudLibrary` carries it out.
//
// Beside the files, out of sight, is one small record for each book: which book in your library
// the file is, and what the app knows about it. It lives in your iCloud too, never on our servers.

/// A book file in the app's iCloud folder, whether or not this device has downloaded it.
struct CloudFile: Hashable, Sendable {
    /// Path inside the folder, with the file's real name.
    var path: String
    var size: Int64
    var isDownloaded = true
    /// False while an older version is here and the newest is on its way.
    var isCurrent = true
    var isUploaded = true
    /// 0 to 1, while it is coming down.
    var downloaded: Double?
    /// iCloud turned it away because the reader's storage is full.
    var isTurnedAway = false
    /// When its content last changed: a record can say something new at the same size.
    var changedAt: Date?

    var name: String { (path as NSString).lastPathComponent }
    var ext: String { (path as NSString).pathExtension.lowercased() }
    var withoutProgress: CloudFile {
        var file = self
        file.downloaded = nil
        return file
    }
}

/// What the app keeps in iCloud about one book.
struct CloudRecord: Codable, Equatable {
    /// The file's own key (`LocalBook.cloudKey`), the same on every device.
    var key: String
    var path: String
    var size: Int64
    var title: String
    var authors: [String]
    var identifier: String?
    var isbn13: String?
    var comic: LocalComic?
    /// The Book Worms account the link below belongs to. iCloud goes by Apple Account, so two
    /// readers who share an iPad share the files, but not each other's libraries.
    var owner: UUID?
    var entryId: UUID?
    var bookId: UUID?
    /// `LocalBook.keepsShelfCover`, as it was when the link was made.
    var keepsShelfCover: Bool?
    /// "Remove from all devices" was chosen then. The other devices let go of their copies.
    var removedAt: Date?

    /// What a book on this device says about itself.
    init?(_ book: LocalBook, size: Int64, owner: UUID) {
        guard let key = book.cloudKey, let path = book.cloudPath else { return nil }
        self.key = key
        self.path = path
        self.size = size
        title = book.title
        authors = book.authors
        identifier = book.identifier
        isbn13 = book.isbn13
        // The comic's facts, not where the reader is in it.
        comic = book.comic.map {
            var facts = $0
            facts.page = 0
            facts.bookmarks = nil
            facts.vertical = nil
            return facts
        }
        self.owner = owner
        entryId = book.shelfEntryId
        bookId = book.auroraBookId
        keepsShelfCover = book.keepsShelfCover
    }

    func isFor(_ reader: UUID) -> Bool { owner == nil || owner == reader }

    /// Whether this says to let go of `book`: removed from all devices after it was added here.
    /// Added again since, the book stays, and its record starts over.
    func isRemoval(of book: LocalBook, reader: UUID) -> Bool {
        guard let removedAt else { return false }
        return isFor(reader) && removedAt > book.addedAt
    }
}

extension LocalBook {
    /// How the app knows this file again on another device. A comic's is made from the file's
    /// size and page count.
    var cloudKey: String? { bookKey ?? identifier }

    /// The file is in iCloud, or another of the reader's places, and hasn't been downloaded here yet.
    var isAway: Bool { awaitsDownload == true }

    /// A book in the iCloud folder that this device doesn't have yet. It lists, links and shows
    /// a cover like any other; its file comes down the first time it is opened.
    init(away file: CloudFile, record: CloudRecord?, now: Date = Date()) {
        let isEpub = file.ext == "epub"
        let comicName = isEpub ? nil : ComicName(parsing: file.name)
        self.init(
            id: UUID(), fileName: "",
            title: record?.title ?? comicName?.title ?? (file.name as NSString).deletingPathExtension,
            authors: record?.authors ?? [], identifier: record?.identifier, isbn13: record?.isbn13,
            addedAt: now, bookKey: record?.key
        )
        if !isEpub {
            comic = record?.comic ?? LocalComic(
                pageCount: 0, format: file.ext == "pdf" ? "pdf" : "zip",
                series: comicName?.series, number: comicName?.number, volume: comicName?.volume, year: comicName?.year
            )
        }
        cloudPath = file.path
        awaitsDownload = true
    }

    /// The downloaded file, read by the importer, takes the place of the one that was awaited.
    /// The reader's own things stay: the link, the page they are on, the cover already here.
    /// - Parameter known: iCloud's record is about this very file, so what it says stands. A
    ///   CBR is kept as the CBZ it was turned into, whose size would give it another key here.
    mutating func arrived(as file: LocalBook, known: Bool) {
        fileName = file.fileName
        awaitsDownload = nil
        coverFileName = coverFileName ?? file.coverFileName
        if known {
            // A place that isn't iCloud knows the book, but not the file's own key.
            identifier = identifier ?? file.identifier
            isbn13 = isbn13 ?? file.isbn13
            bookKey = bookKey ?? file.bookKey
        } else {
            title = file.title
            authors = file.authors
            identifier = file.identifier
            isbn13 = file.isbn13
            bookKey = file.bookKey
        }
        if var facts = file.audio {
            if let mine = audio {
                facts.position = min(mine.position, facts.totalSeconds)
                facts.lastPlayedAt = mine.lastPlayedAt
                facts.narrators = mine.narrators ?? facts.narrators
            }
            audio = facts
        }
        guard var facts = file.comic else { return comic = nil }
        if let mine = comic {
            facts.page = min(mine.page, max(0, facts.pageCount - 1))
            facts.bookmarks = mine.bookmarks
            facts.vertical = mine.vertical
            if known {
                facts.rightToLeft = mine.rightToLeft
                facts.series = mine.series ?? facts.series
                facts.number = mine.number ?? facts.number
                facts.volume = mine.volume ?? facts.volume
                facts.year = mine.year ?? facts.year
            }
        }
        comic = facts
    }
}

enum CloudShelf {
    /// What to do so this device and the iCloud folder agree.
    struct Plan: Equatable {
        /// Books here whose file is already in the folder, or was renamed there.
        var settle: [UUID: String] = [:]
        var upload: [UUID] = []
        /// Files this device doesn't have, each with its record.
        var arrive: [CloudFile] = []
        /// "Remove from all devices", chosen on another one.
        var remove: [UUID] = []
        /// Never downloaded here, and no longer in the folder.
        var forget: [UUID] = []
    }

    /// Call only with a complete listing: a file that merely hasn't been listed yet would look deleted.
    /// - Parameter doubles: files known to be second copies of a book that is here.
    static func plan(books: [LocalBook], files: [CloudFile], records: [String: CloudRecord], reader: UUID, doubles: Set<String> = []) -> Plan {
        var plan = Plan()
        let listed = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var claimed = Set(books.compactMap(\.cloudPath).filter { listed[$0] != nil })
        // Never somebody else's book, which goes back.
        let mine = books.filter { !$0.isAudio && !$0.isBorrowed }

        for book in mine {
            guard let path = book.cloudPath, listed[path] == nil else { continue }
            let record = book.cloudKey.flatMap { records[$0] }
            if let record, record.isRemoval(of: book, reader: reader) {
                plan.remove.append(book.id)
            } else if let record, let found = renamed(record, in: files, claimed: claimed, records: records) {
                plan.settle[book.id] = found
                claimed.insert(found)
            } else if book.isAway {
                plan.forget.append(book.id)
            }
            // Otherwise the reader deleted it from the folder themselves. The copy here stays,
            // and says it isn't in iCloud; it doesn't go back up unless they ask.
        }

        for book in mine where book.cloudPath == nil && !book.isAway {
            if let record = book.cloudKey.flatMap({ records[$0] }), record.removedAt == nil,
               listed[record.path] != nil, !claimed.contains(record.path) {
                plan.settle[book.id] = record.path
                claimed.insert(record.path)
            } else if book.home == nil {
                // What a home server keeps stays there: a copy in iCloud would only fill it up.
                plan.upload.append(book.id)
            }
        }

        let here = Set(mine.compactMap(\.cloudKey))
        for file in files where !claimed.contains(file.path) && !doubles.contains(file.path) {
            // The same book put in the folder by two devices at once shows once.
            if let record = record(for: file, in: records), here.contains(record.key) { continue }
            plan.arrive.append(file)
        }
        return plan
    }

    /// The record about this very file: the same name and size.
    static func record(for file: CloudFile, in records: [String: CloudRecord]) -> CloudRecord? {
        records.values.first { $0.path == file.path && $0.size == file.size && $0.removedAt == nil }
    }

    /// Where a file went that is no longer under its old name: the only unknown file of its kind
    /// and size.
    private static func renamed(_ record: CloudRecord, in files: [CloudFile], claimed: Set<String>, records: [String: CloudRecord]) -> String? {
        let known = Set(records.values.filter { $0.key != record.key }.map(\.path))
        let ext = (record.path as NSString).pathExtension.lowercased()
        let like = files.filter { $0.size == record.size && $0.size > 0 && $0.ext == ext && !claimed.contains($0.path) && !known.contains($0.path) }
        return like.count == 1 ? like[0].path : nil
    }

    // MARK: - Which book a file is

    enum LinkChange: Equatable {
        case none
        /// The link was changed here: say so in the record.
        case tell
        /// It was changed on another device: link (or unlink) here too.
        case follow(UUID?)
    }

    /// Compares the book's link here, the one the two last agreed on, and the record's.
    static func linkChange(_ book: LocalBook, record: CloudRecord, reader: UUID) -> LinkChange {
        guard record.isFor(reader), book.shelfEntryId != record.entryId else { return .none }
        return book.shelfEntryId == book.cloudEntryId ? .follow(record.entryId) : .tell
    }

    // MARK: - Names

    /// What a book's file is called in the folder: "Piranesi - Susanna Clarke.epub".
    static func fileName(for book: LocalBook, ext: String) -> String {
        var name = book.title
        if !book.isComic, let author = book.authors.first, !author.isEmpty { name += " - \(author)" }
        name = cleaned(name)
        return "\(name.isEmpty ? "Book" : name).\(ext)"
    }

    /// What a file system takes as one name, whatever was in it. It allows 255 bytes, and a number
    /// and an ending may be added.
    static func cleaned(_ name: String) -> String {
        var name = String(name.map { "/:\\?%*|\"<>\n\r\t".contains($0) ? " " : $0 })
        name = name.split(separator: " ").joined(separator: " ")
        // A name that starts with a dot is hidden.
        while name.hasPrefix(".") { name.removeFirst() }
        while name.utf8.count > 200 { name.removeLast() }
        return name.trimmingCharacters(in: .whitespaces)
    }

    /// "Piranesi.epub", then "Piranesi 2.epub".
    static func numbered(_ name: String, _ number: Int) -> String {
        guard number > 1 else { return name }
        let whole = name as NSString
        return "\(whole.deletingPathExtension) \(number).\(whole.pathExtension)"
    }
}
