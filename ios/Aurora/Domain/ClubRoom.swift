import Foundation

/// What makes a club's page one to be proud of (Connor's picks, 2026-12-27 and 2026-12-29). It
/// opens with the book the club is reading and where everyone is, then its numbers. The club's
/// room is a card further down: a lit shelf with the book it finished last and a keepsake at each
/// end, and under it the club's seals and its members' portraits. The whole page wears the club's
/// color (ClubLook.pageColor).
///
/// This is what club_room() answers, which decides who may see whose books, with the words and
/// the choices that go with it. Mirrors src/domain/club-room.ts; ClubRoomTests repeats its cases.
struct ClubRoom: Equatable {
    struct Reading: Equatable {
        let thisYear: Int
        let allTime: Int
    }

    /// A book two or more members have finished.
    struct Shared: Equatable, Identifiable {
        let book: SpaceBook
        let readers: [UUID]
        var id: UUID { book.id }
    }

    /// When the club was made.
    var since: String
    var founder: UUID?
    var booksRead = 0
    /// Only the members whose reading you may see.
    var members: [UUID: Reading] = [:]
    var sharedCount = 0
    /// Most readers first.
    var shared: [Shared] = []

    // MARK: What it has read

    /// "3 club books done", "124 books read", "21 in common", "17 days together". A number that is still 0 waits.
    func stats(clubBooks: Int = 0, now: Date = .now, zone: TimeZone = .current) -> [BigNumber] {
        let made = Timestamp.date(since) ?? now
        let days = max(1, BuddySchedule.daysBetween(DateFormatting.text(made, "yyyy-MM-dd", zone: zone), DateFormatting.text(now, "yyyy-MM-dd", zone: zone)) ?? 1)
        return [
            BigNumber(value: clubBooks, label: clubBooks == 1 ? "club book done" : "club books done"),
            BigNumber(value: booksRead, label: booksRead == 1 ? "book read" : "books read"),
            BigNumber(value: sharedCount, label: "in common"),
            BigNumber(value: days, label: days == 1 ? "day together" : "days together"),
        ].filter { $0.value > 0 }
    }

    // MARK: The shelves

    /// Books on the room's top shelf.
    static let shelfBooks = 3

    /// The books on the room's top shelf: `last` first and largest, then the others.
    struct Shelf: Equatable {
        var last: SpaceBook?
        var others: [SpaceBook] = []
    }

    /// Only books the club read together: the one it finished last first (`finished` is latest
    /// first), then the ones before it. The club's favorite always has a place: when it's further
    /// back, it takes the last one. The one it is reading now is at the top of the page, so not here.
    static func shelf(current: SpaceBook?, finished: [SpaceBook], favorite: UUID? = nil) -> Shelf {
        var ids = Set(current.map { [$0.id] } ?? [])
        var titles = Set(current.map { [titleKey($0.title)] } ?? [])
        // Another edition of a book already there is the same book to look at.
        let own = finished.filter { book in
            if ids.contains(book.id) || titles.contains(titleKey(book.title)) { return false }
            ids.insert(book.id)
            titles.insert(titleKey(book.title))
            return true
        }
        var shown = Array(own.prefix(shelfBooks))
        if let loved = own.firstIndex(where: { $0.id == favorite }), loved >= shelfBooks { shown[shelfBooks - 1] = own[loved] }
        return Shelf(last: shown.first, others: Array(shown.dropFirst()))
    }

    private static let fractions = ["½": "1/2", "¼": "1/4", "¾": "3/4", "⅓": "1/3", "⅔": "2/3", "⅛": "1/8", "⅜": "3/8", "⅝": "5/8", "⅞": "7/8"]

    /// Lowercase, accents and punctuation stripped, so "Carl’s" matches "Carl's". The website's
    /// titleKey (src/domain/covers.ts).
    static func titleKey(_ title: String) -> String {
        let spelled = title.map { fractions[String($0)].map { " \($0) " } ?? String($0) }.joined()
        // Any script's letters and digits stay.
        let plain = spelled.decomposedStringWithCompatibilityMapping.replacingOccurrences(of: #"[\u0300-\u036F]"#, with: "", options: .regularExpression)
        return plain.lowercased().replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    /// The second shelf holds this many things: seals first, then portraits.
    static let places = 6
    static let seals = 2

    /// Which seals and portraits stand on the second shelf, and how many members are left over ("+3").
    static func portraits<S, M>(seals all: [S], members: [M]) -> (seals: [S], members: [M], more: Int) {
        let shown = Array(all.prefix(seals))
        let places = places - shown.count
        // The "+3" stands in a place of its own.
        let people = members.count > places ? Array(members.prefix(places - 1)) : members
        return (shown, people, members.count - people.count)
    }

    // MARK: Books in common

    /// Shown before "All 21": one row.
    static let sharedShown = 4

    /// The card before there is anything in it.
    static func sharedEmpty(members: Int) -> String {
        members < 2 ? "Once someone joins, the books you've both finished show up here." : "Nothing yet. Finish a book someone here has read and it shows up here."
    }

    /// Who read it, for VoiceOver: "Ana, Sam and Leo".
    static func sharedReaders(_ names: [String]) -> String { names.isEmpty ? "members" : Words.listed(names) }

    private static let countWords = ["", "", "both", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]

    /// "All four of you have read", before the title of the book the most members have finished.
    /// Nil when it's only a pair of them.
    static func sharedLine(_ shared: [Shared], members: Int) -> (text: String, book: SpaceBook)? {
        guard let top = shared.first else { return nil }
        let n = top.readers.count
        let word = countWords.indices.contains(n) ? countWords[n] : Words.formatCount(n)
        if n >= members { return (n == 2 ? "Both of you have read" : "All \(word) of you have read", top.book) }
        guard n >= 3 else { return nil }
        return ("\(word.prefix(1).uppercased())\(word.dropFirst()) of you have read", top.book)
    }

    // MARK: Members

    /// Members listed on the page; the rest are on People.
    static let memberRows = 6

    /// The line under a member's name: where they are in the club's book, else what they have
    /// read, else since when they're here (also for someone who keeps their reading to themselves).
    static func memberLine(current: String?, place: (percent: Double, finished: Bool)?, reading: Reading?, joinedAt: String) -> String {
        if let current, let place, place.finished { return "Finished \(current)" }
        if current != nil, let place, place.percent > 0 { return "At \(Percent.text(place.percent))" }
        if let reading, reading.thisYear > 0 { return "\(Words.counted(reading.thisYear, "book")) this year" }
        if let reading, reading.allTime > 0 { return "\(Words.counted(reading.allTime, "book")) read" }
        return "Joined \(DateFormatting.text(day: joinedAt, "MMMM yyyy") ?? "")"
    }

    /// One badge a member: a title they hold, else what they are to the club.
    static func memberBadge(_ userId: UUID, role: ClubRole, founder: UUID?, superlatives: ClubSuperlatives) -> String? {
        if superlatives.enabled, let title = superlatives.titles.first(where: { $0.holders.contains(userId) }) { return title.key.title }
        if userId == founder { return "Founder" }
        return role == .owner ? "Owner" : role == .admin ? "Admin" : nil
    }

    // MARK: Trophies

    /// Seals on the trophies card, earned ones first.
    static let trophies = 6

    /// "Next: read 900 pages together in December", from the quest the club is on.
    static func nextTrophy(_ open: [QuestRow]) -> String? {
        open.first.map { "Next: \($0.title.prefix(1).lowercased())\($0.title.dropFirst())" }
    }

    // MARK: The club's color

    /// The club's page in its own color. A club with no color and no emblem to take one from keeps
    /// the app's look.
    static func theme(_ look: ClubLook) -> PageTheme? {
        guard let color = look.pageColor else { return nil }
        return PageTheme(backdrop: .custom, accent: .custom, accentColor: color, backdropColor: color)
    }
}

extension ClubRoom: Decodable {
    private enum CodingKeys: String, CodingKey { case since, founder, members, shared, booksRead = "books_read", sharedCount = "shared_count" }

    /// A count that may come as a number or as text; anything else is 0.
    private struct Whole: Decodable {
        let value: Int
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            let number = (try? c.decode(Double.self)) ?? (try? c.decode(String.self)).flatMap(Double.init) ?? 0
            value = number.isFinite ? max(0, Int(number.rounded(.down))) : 0
        }
    }

    private struct Member: Decodable {
        let id: UUID
        let thisYear: Whole?
        let allTime: Whole?
        enum CodingKeys: String, CodingKey { case id, thisYear = "this_year", allTime = "all_time" }
    }

    private struct Readers: Decodable {
        let readers: [Lossy<UUID>]
    }

    private struct SharedRow: Decodable {
        let shared: Shared
        init(from decoder: Decoder) throws {
            shared = Shared(book: try SpaceBook(from: decoder), readers: try Readers(from: decoder).readers.compactMap(\.value))
        }
    }

    /// What club_room() returned. Someone who isn't in the club gets null, which has no `since`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func whole(_ key: CodingKeys) -> Int { ((try? c.decodeIfPresent(Whole.self, forKey: key)) ?? nil)?.value ?? 0 }
        since = try c.decode(String.self, forKey: .since)
        founder = (try? c.decodeIfPresent(UUID.self, forKey: .founder)) ?? nil
        booksRead = whole(.booksRead)
        let people = ((try? c.decodeIfPresent([Lossy<Member>].self, forKey: .members)) ?? nil) ?? []
        members = Dictionary(people.compactMap(\.value).map { ($0.id, Reading(thisYear: $0.thisYear?.value ?? 0, allTime: $0.allTime?.value ?? 0)) }, uniquingKeysWith: { a, _ in a })
        let rows = ((try? c.decodeIfPresent([Lossy<SharedRow>].self, forKey: .shared)) ?? nil) ?? []
        shared = rows.compactMap { $0.value?.shared }.filter { $0.readers.count > 1 }
        sharedCount = max(shared.count, whole(.sharedCount))
    }
}

/// How the room is decorated (clubs.room_shelf, clubs.room_keepsakes): the shelf everything stands
/// on and up to two keepsakes, the first at its left end, the second at its right.
struct RoomLook: Equatable {
    /// A room always has a shelf, so plain isn't one of them.
    static let shelves: [ShelfLook.Style] = [.glass, .oak, .walnut, .white]
    static let maxKeepsakes = 2
    /// In every room from the start. Any other is one the person decorating has earned.
    static let freeKeepsakes: [Keepsake] = [.candle, .plant]

    var shelf = ShelfLook.Style.glass
    var keepsakes: [Keepsake] = [.candle, .plant]

    /// What someone decorating can put out: the two every room has, what's out already, and their own.
    static func choices(earned: [Keepsake], out: [Keepsake]) -> [Keepsake] {
        Keepsake.allCases.filter { freeKeepsakes.contains($0) || earned.contains($0) || out.contains($0) }
    }

    /// Tapping a keepsake puts it out or away. With both places taken, the one put out first makes room.
    static func toggling(_ keepsake: Keepsake, in out: [Keepsake]) -> [Keepsake] {
        out.contains(keepsake) ? out.filter { $0 != keepsake } : Array((out + [keepsake]).suffix(maxKeepsakes))
    }
}

extension RoomLook: Decodable {
    private enum CodingKeys: String, CodingKey { case shelf = "room_shelf", keepsakes = "room_keepsakes" }

    /// A room as it's stored, with anything this app can't draw left out.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        if let raw = (try? c.decodeIfPresent(String.self, forKey: .shelf)) ?? nil, let style = Self.shelves.first(where: { $0.rawValue == raw }) { shelf = style }
        if let raw = (try? c.decodeIfPresent([String].self, forKey: .keepsakes)) ?? nil { keepsakes = Array(ShelfLook.clean(raw).prefix(Self.maxKeepsakes)) }
    }
}

/// The room's words, the same as ROOM_WORDS and CLUB_CARD on the website (club-room.test.ts checks).
enum RoomWords {
    static let decorate = "Decorate"
    static let card = "Club card"
    static let room = "Club room"
    static let shelf = "Shelf"
    static let keepsakes = "Keepsakes"
    static let notEarned = "You can only set out keepsakes you've earned."
    static let decorateIntro = "The club's shelf, with the book it finished last and a keepsake at each end. The page's color is picked below it."
    static let keepsakesHint = "Up to two. Every room has the candle and the plant; the rest are ones you've earned for your own shelves."
    /// Before the title of the book it finished last, under the shelf.
    static let finished = "The club finished"
    /// The same line until there is one.
    static let firstBook = "The first book the club finishes goes here."
    static let save = "Save room"
    static let notSaved = "Couldn't save. Only the owner and admins can decorate the club's room."

    /// The club card, a picture to share.
    static let cardNote = "The picture has the club's name, what it has read, and books you have in common. It names nobody."
    static let invitePrompt = "Want someone to join?"
    static let inviteButton = "Invite people"
    static func cardAlt(clubName: String) -> String { "\(Words.possessive(clubName)) club card, on a picture to share" }
}
