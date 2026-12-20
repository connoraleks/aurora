import Foundation
import ReaderKit

// Reader marks on the account: how one book's file of highlights, notes, bookmarks and saved
// words on this device agrees with the reader's account (the annotations table). Pure logic,
// apart from any view or network, so it can be tested. The rules, which the database follows
// too (app.annotations_guard):
//   * The id is made here, so a mark has the same id on every device.
//   * The latest change wins, by the time the change was made.
//   * Removing a mark is a change like any other: other devices are told, then drop it.

/// The lengths the account keeps (the annotations table checks the same).
enum AnnotationLimits {
    static let excerpt = 2000
    static let note = 2000
    static let chapterTitle = 300
    static let context = 1000
    static let bookTitle = 300
    static let href = 1000
    static let bookKey = 500
    /// Rows in one request.
    static let batch = 200

    /// Text as the account takes it: no NUL characters, and at most `max` characters as the
    /// database counts them (Unicode scalars, not the grapheme clusters Swift counts).
    static func clip(_ text: String, _ max: Int) -> String {
        var scalars = String.UnicodeScalarView()
        var count = 0
        for scalar in text.unicodeScalars where scalar.value != 0 {
            guard count < max else { break }
            scalars.append(scalar)
            count += 1
        }
        return String(scalars)
    }

    static func clip(_ text: String?, _ max: Int) -> String? {
        text.map { clip($0, max) }
    }

    /// A highlight colour the account accepts: a short lowercase word.
    static func colour(_ name: String?) -> String? {
        guard let name, (1 ... 20).contains(name.count), name.allSatisfy({ $0.isASCII && $0.isLowercase && $0.isLetter }) else { return nil }
        return name
    }
}

/// Times as they travel between this device and the account.
enum AnnotationTime {
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Reads a time from the account, whatever its fraction of a second (none, ".5", ".123456").
    static func date(_ string: String) -> Date? {
        guard let dot = string.firstIndex(of: ".") else { return plain.date(from: string) }
        let afterDot = string.index(after: dot)
        let zone = string[afterDot...].firstIndex { !$0.isNumber } ?? string.endIndex
        let digits = string[afterDot ..< zone]
        let millis = String((digits + "000").prefix(3))
        return withFraction.date(from: String(string[..<dot]) + "." + millis + String(string[zone...]))
    }

    static func string(_ date: Date) -> String { withFraction.string(from: date) }

    /// When a change made now says it happened: now, or just after the change it replaces
    /// when that is stamped later (another device's clock runs ahead), so it always wins
    /// over what this device had seen. Whole seconds, which is what this device's file keeps.
    static func stamp(after last: Date? = nil, now: Date = Date()) -> Date {
        let whole = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        guard let last, whole <= last else { return whole }
        return Date(timeIntervalSince1970: last.timeIntervalSince1970.rounded(.down) + 1)
    }
}

/// One book's marks as kept in its file on this device, with what still has to be sent.
struct AnnotationFile: Codable, Equatable {
    /// A mark removed here that the account hasn't been told about yet.
    struct Removal: Codable, Equatable {
        var id: UUID
        var at: Date
    }

    static let currentVersion = 2

    var version = AnnotationFile.currentVersion
    var bookKey: String
    var annotations: [Annotation] = []
    /// Marks added or changed here and not yet sent.
    var unsynced: Set<UUID> = []
    var removed: [Removal] = []
    /// The account these marks are kept with. Nil until the first sync; a file kept with
    /// one account is left alone while someone else is signed in on this device.
    var owner: UUID?
    /// The catalog book this file reads for, as last known (its link in the library here, or
    /// what another device said), and the one the account's rows were last given.
    var book: UUID?
    var sentBook: UUID?

    init(bookKey: String, annotations: [Annotation] = []) {
        self.bookKey = bookKey
        self.annotations = annotations
    }

    enum CodingKeys: String, CodingKey {
        case version, bookKey, annotations, unsynced, removed, owner, book, sentBook
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bookKey = try c.decode(String.self, forKey: .bookKey)
        annotations = try c.decodeIfPresent([Annotation].self, forKey: .annotations) ?? []
        owner = try c.decodeIfPresent(UUID.self, forKey: .owner)
        book = try c.decodeIfPresent(UUID.self, forKey: .book)
        sentBook = try c.decodeIfPresent(UUID.self, forKey: .sentBook)
        removed = try c.decodeIfPresent([Removal].self, forKey: .removed) ?? []
        // No list of what's waiting: a file from before marks were kept with the account, or
        // one an older version of the app rewrote. Nothing in it is known to have been sent.
        unsynced = try c.decodeIfPresent(Set<UUID>.self, forKey: .unsynced) ?? Set(annotations.map(\.id))
        version = AnnotationFile.currentVersion
    }

    /// Whether anything here still has to be sent.
    var hasUnsent: Bool {
        !unsynced.isEmpty || !removed.isEmpty || (book != nil && book != sentBook)
    }
}

/// A mark as the account sends it (annotations_since()).
struct RemoteAnnotation: Decodable, Equatable {
    let id: UUID
    let bookKey: String
    var bookId: UUID?
    let kind: String
    var chapterIndex: Int
    var charOffset: Int
    var length: Int
    var href: String?
    var color: String?
    var excerpt: String
    var note: String?
    var chapterTitle: String?
    var context: String?
    var bookTitle: String?
    var createdAt: String
    var updatedAt: String
    var deletedAt: String?
    /// The account's own clock when it took this change: the place to ask from next time.
    var syncedAt: String

    enum CodingKeys: String, CodingKey {
        case id, kind, length, href, color, excerpt, note, context
        case bookKey = "book_key"
        case bookId = "book_id"
        case chapterIndex = "chapter_index"
        case charOffset = "char_offset"
        case chapterTitle = "chapter_title"
        case bookTitle = "book_title"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
        case syncedAt = "synced_at"
    }

    var isRemoved: Bool { deletedAt != nil }

    /// The mark for this device's file; nil when it is of a kind this version doesn't know,
    /// or its times can't be read.
    func annotation() -> Annotation? {
        guard let kind = Annotation.Kind(rawValue: kind), let updated = AnnotationTime.date(updatedAt) else { return nil }
        return Annotation(
            id: id, kind: kind, position: Position(index: chapterIndex, offset: charOffset, href: href), length: length,
            colour: color, excerpt: excerpt, note: note, chapterTitle: chapterTitle,
            createdAt: AnnotationTime.date(createdAt) ?? updated, updatedAt: updated,
            context: context, bookTitle: bookTitle
        )
    }
}

/// A mark as this device sends it: every field every time, so a batch has one shape.
struct AnnotationRow: Encodable, Equatable {
    let id: UUID
    let bookKey: String
    let bookId: UUID?
    let kind: String
    let chapterIndex: Int
    let charOffset: Int
    let length: Int
    let href: String?
    let color: String?
    let excerpt: String
    let note: String?
    let chapterTitle: String?
    let context: String?
    let bookTitle: String?
    let createdAt: String
    let updatedAt: String

    init(_ mark: Annotation, bookKey: String, bookId: UUID?) {
        id = mark.id
        self.bookKey = AnnotationLimits.clip(bookKey, AnnotationLimits.bookKey)
        self.bookId = bookId
        kind = mark.kind.rawValue
        chapterIndex = max(0, mark.position.index)
        charOffset = max(0, mark.position.offset)
        length = max(0, mark.length)
        href = AnnotationLimits.clip(mark.position.href, AnnotationLimits.href)
        color = AnnotationLimits.colour(mark.colour)
        excerpt = AnnotationLimits.clip(mark.excerpt, AnnotationLimits.excerpt)
        let words = mark.note.map { AnnotationLimits.clip($0, AnnotationLimits.note) }
        note = words?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? words : nil
        chapterTitle = AnnotationLimits.clip(mark.chapterTitle, AnnotationLimits.chapterTitle)
        context = AnnotationLimits.clip(mark.context, AnnotationLimits.context)
        bookTitle = AnnotationLimits.clip(mark.bookTitle, AnnotationLimits.bookTitle)
        createdAt = AnnotationTime.string(mark.createdAt)
        updatedAt = AnnotationTime.string(mark.updatedAt)
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, length, href, color, excerpt, note, context
        case bookKey = "book_key"
        case bookId = "book_id"
        case chapterIndex = "chapter_index"
        case charOffset = "char_offset"
        case chapterTitle = "chapter_title"
        case bookTitle = "book_title"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(bookKey, forKey: .bookKey)
        try c.encode(bookId, forKey: .bookId)
        try c.encode(kind, forKey: .kind)
        try c.encode(chapterIndex, forKey: .chapterIndex)
        try c.encode(charOffset, forKey: .charOffset)
        try c.encode(length, forKey: .length)
        try c.encode(href, forKey: .href)
        try c.encode(color, forKey: .color)
        try c.encode(excerpt, forKey: .excerpt)
        try c.encode(note, forKey: .note)
        try c.encode(chapterTitle, forKey: .chapterTitle)
        try c.encode(context, forKey: .context)
        try c.encode(bookTitle, forKey: .bookTitle)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        // A mark that is here is not removed: saving it again brings it back everywhere.
        try c.encodeNil(forKey: .deletedAt)
    }
}

/// Bringing what the account has into one book's file, and working out what to send.
enum AnnotationMerge {
    /// Applies the account's rows for this book to its file. The latest change wins; a change
    /// made here and not yet sent is kept unless the account's is newer. Returns whether the
    /// marks themselves changed (so a page showing them should draw again).
    @discardableResult
    static func apply(_ rows: [RemoteAnnotation], to file: inout AnnotationFile) -> Bool {
        var changed = false
        for row in rows where row.bookKey == file.bookKey {
            guard let updated = AnnotationTime.date(row.updatedAt) else { continue }
            // Another device knows which catalog book this file reads for.
            if file.book == nil, let book = row.bookId {
                file.book = book
                file.sentBook = book
            }
            if let pending = file.removed.firstIndex(where: { $0.id == row.id }) {
                // Removed here, not yet sent. The account's row only stands if it is newer.
                if row.isRemoved {
                    file.removed.remove(at: pending)
                } else if updated > file.removed[pending].at, let mark = row.annotation() {
                    file.removed.remove(at: pending)
                    file.annotations.append(mark)
                    changed = true
                }
                continue
            }
            if let index = file.annotations.firstIndex(where: { $0.id == row.id }) {
                let local = file.annotations[index]
                let unsent = file.unsynced.contains(row.id)
                guard updated > local.updatedAt || (updated == local.updatedAt && !unsent) else { continue }
                if row.isRemoved {
                    file.annotations.remove(at: index)
                    file.unsynced.remove(row.id)
                    changed = true
                } else if let mark = row.annotation() {
                    file.unsynced.remove(row.id)
                    if mark != local {
                        file.annotations[index] = mark
                        changed = true
                    }
                }
                continue
            }
            if !row.isRemoved, let mark = row.annotation() {
                file.annotations.append(mark)
                changed = true
            }
        }
        return changed
    }

    /// The rows to send for this file: every mark changed here since the last send.
    static func rows(for file: AnnotationFile) -> [AnnotationRow] {
        file.annotations
            .filter { file.unsynced.contains($0.id) }
            .map { AnnotationRow($0, bookKey: file.bookKey, bookId: file.book) }
    }

    /// After a send: the marks that haven't changed again since are no longer waiting.
    static func markSent(_ rows: [AnnotationRow], in file: inout AnnotationFile) {
        for row in rows {
            guard let mark = file.annotations.first(where: { $0.id == row.id }) else {
                file.unsynced.remove(row.id)
                continue
            }
            if AnnotationTime.string(mark.updatedAt) == row.updatedAt { file.unsynced.remove(row.id) }
        }
    }

    /// Removals waiting to be sent, grouped by when they were made (one request each).
    static func removals(for file: AnnotationFile) -> [(at: Date, ids: [UUID])] {
        Dictionary(grouping: file.removed, by: \.at)
            .map { (at: $0.key, ids: $0.value.map(\.id)) }
            .sorted { $0.at < $1.at }
    }
}

/// One of your highlights on a book's page (my_book_marks()).
struct BookMark: Decodable, Identifiable, Hashable {
    let id: UUID
    let kind: String
    var excerpt: String
    var note: String?
    var color: String?
    var chapterTitle: String?
    var chapterIndex: Int
    var updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id, kind, excerpt, note, color
        case chapterTitle = "chapter_title"
        case chapterIndex = "chapter_index"
        case updatedAt = "updated_at"
    }
}

/// Words for "Your highlights" on a book's page. Mirrors src/domain/marks.ts on the website.
enum BookMarksCopy {
    static let noteMax = AnnotationLimits.note

    /// A note as it's stored: line ends tidied, trimmed, at most 2,000 characters; nil when nothing is left.
    static func cleanNote(_ text: String) -> String? {
        let tidy = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tidy.isEmpty else { return nil }
        return AnnotationLimits.clip(tidy, noteMax).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The short answer on the row: "12" or "12 · 3 notes".
    static func summary(_ marks: [BookMark]) -> String {
        let notes = marks.filter { $0.note?.isEmpty == false }.count
        let count = marks.count.formatted(.number.locale(Locale(identifier: "en_US")))
        return notes == 0 ? count : "\(count) · \(notes) \(notes == 1 ? "note" : "notes")"
    }

    /// A highlight to paste somewhere else: the passage in quotes, the note under it, then the book.
    static func shareText(excerpt: String, note: String?, title: String, authors: [String]) -> String {
        let from = authors.first.map { "\(title), \($0)" } ?? title
        return ["\u{201C}\(excerpt)\u{201D}", note?.isEmpty == false ? note : nil, from].compactMap { $0 }.joined(separator: "\n")
    }

    /// When a change made on the book's page says it happened: now, or a moment after the
    /// last change when that is stamped later, so it wins. Same as nextChangeTime on the website.
    static func nextChangeTime(after last: String?, now: Date = Date()) -> String {
        guard let last, let was = AnnotationTime.date(last), was >= now else { return AnnotationTime.string(now) }
        return AnnotationTime.string(was.addingTimeInterval(0.001))
    }
}
