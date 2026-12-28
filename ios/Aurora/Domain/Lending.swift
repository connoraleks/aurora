import Foundation

/// The lending shelf: paper books and comics friends lend each other. One copy, one reader at a
/// time, and it is always its owner's. The database decides who sees what and who gets it next
/// (my_lending(), my_borrowing(), friends_lending()); this holds the shapes, the grouping and
/// the wording. Mirrors src/domain/lending.ts, and the tests on both sides use the same cases.
enum LendingRules {
    static let noteMax = 140
    static let messageMax = 200
    /// When whoever has it is reminded: two weeks, four, or no date.
    static let remindChoices = [RemindChoice(days: 14, label: "2 weeks"), RemindChoice(days: 28, label: "4 weeks"), RemindChoice(days: nil, label: "No date")]

    struct RemindChoice: Identifiable, Equatable {
        let days: Int?
        let label: String
        var id: String { label }
    }

    /// What a copy starts with when you lend it from its menu.
    static let remindFirst = 28
    /// Two more weeks can be asked for in the last week.
    static let moreTimeDays = 7
    /// How close the day is before it waits in Social's For you.
    static let dueSoonDays = 3
}

/// Who asked for a copy of yours, in the order they asked.
struct LoanRequest: Decodable, Identifiable, Hashable {
    let id: UUID
    let person: Person?
    let askedAt: String
    let message: String?

    enum CodingKeys: String, CodingKey {
        case id, person, message
        case askedAt = "asked_at"
    }

    init(id: UUID, person: Person?, askedAt: String = "", message: String? = nil) {
        self.id = id
        self.person = person
        self.askedAt = askedAt
        self.message = message
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        person = c.maybe(.person)
        askedAt = c.maybe(.askedAt) ?? ""
        message = c.words(.message)
    }
}

/// One of your copies: on the lending shelf, out with a friend, or both.
struct MyCopy: Decodable, Identifiable, Hashable {
    struct Loan: Decodable, Hashable, Identifiable {
        let id: UUID
        let person: Person?
        /// Date-only, YYYY-MM-DD.
        let dueOn: String?
        let askedBack: Bool
        /// Only when their privacy lets you see how far they are.
        let percent: Double?

        enum CodingKeys: String, CodingKey {
            case id, person, percent
            case dueOn = "due_on"
            case askedBack = "asked_back"
        }

        init(id: UUID, person: Person?, dueOn: String? = nil, askedBack: Bool = false, percent: Double? = nil) {
            self.id = id
            self.person = person
            self.dueOn = dueOn
            self.askedBack = askedBack
            self.percent = percent
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            person = c.maybe(.person)
            dueOn = c.day(.dueOn)
            askedBack = c.maybe(.askedBack) ?? false
            percent = c.maybe(.percent)
        }
    }

    let userBookId: UUID
    let book: SpaceBook
    let on: Bool
    let remindDays: Int?
    let note: String?
    /// You asked for it back: it's yours until you lend it again.
    let kept: Bool
    let loan: Loan?
    let waiting: [LoanRequest]
    var id: UUID { userBookId }

    enum CodingKeys: String, CodingKey {
        case book, on, note, kept, loan, waiting
        case userBookId = "user_book_id"
        case remindDays = "remind_days"
    }

    init(userBookId: UUID, book: SpaceBook, on: Bool = true, remindDays: Int? = 28, note: String? = nil, kept: Bool = false, loan: Loan? = nil, waiting: [LoanRequest] = []) {
        self.userBookId = userBookId
        self.book = book
        self.on = on
        self.remindDays = remindDays
        self.note = note
        self.kept = kept
        self.loan = loan
        self.waiting = waiting
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userBookId = try c.decode(UUID.self, forKey: .userBookId)
        book = try c.decode(SpaceBook.self, forKey: .book)
        on = c.maybe(.on) ?? false
        remindDays = c.maybe(.remindDays)
        note = c.words(.note)
        kept = c.maybe(.kept) ?? false
        loan = c.maybe(.loan)
        waiting = c.rows(.waiting)
    }
}

/// A friend's copy you have, or have asked for.
struct Borrowing: Decodable, Identifiable, Hashable {
    enum Status: String, Decodable { case asked, lent }

    let id: UUID
    let status: Status
    let userBookId: UUID
    let owner: Person?
    let book: SpaceBook
    /// Your own entry for it, in whichever edition you track.
    let myBookId: UUID?
    /// Date-only, YYYY-MM-DD.
    let dueOn: String?
    let askedBack: Bool
    let askBackNote: String?
    let note: String?

    enum CodingKeys: String, CodingKey {
        case id, status, owner, book, note
        case userBookId = "user_book_id"
        case myBookId = "my_book_id"
        case dueOn = "due_on"
        case askedBack = "asked_back"
        case askBackNote = "ask_back_note"
    }

    init(id: UUID, status: Status = .lent, userBookId: UUID, owner: Person?, book: SpaceBook, myBookId: UUID? = nil, dueOn: String? = nil,
         askedBack: Bool = false, askBackNote: String? = nil, note: String? = nil) {
        self.id = id
        self.status = status
        self.userBookId = userBookId
        self.owner = owner
        self.book = book
        self.myBookId = myBookId
        self.dueOn = dueOn
        self.askedBack = askedBack
        self.askBackNote = askBackNote
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        status = try c.decode(Status.self, forKey: .status)
        userBookId = try c.decode(UUID.self, forKey: .userBookId)
        owner = c.maybe(.owner)
        book = try c.decode(SpaceBook.self, forKey: .book)
        myBookId = c.maybe(.myBookId)
        dueOn = c.day(.dueOn)
        askedBack = c.maybe(.askedBack) ?? false
        askBackNote = c.words(.askBackNote)
        note = c.words(.note)
    }

    /// Whether this is the copy behind a book's page.
    func isHeld(bookId: UUID) -> Bool { status == .lent && (myBookId == bookId || book.id == bookId) }
}

/// A copy a friend would lend you.
struct FriendCopy: Decodable, Identifiable, Hashable {
    enum State: String, Decodable { case home, out, kept }

    /// Someone in the queue. Nobody's name when you may not see that reader.
    struct Waiting: Decodable, Hashable {
        let person: Person?
        let me: Bool
        let askedAt: String

        enum CodingKeys: String, CodingKey {
            case person, me
            case askedAt = "asked_at"
        }

        init(person: Person? = nil, me: Bool = false, askedAt: String = "") {
            self.person = person
            self.me = me
            self.askedAt = askedAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            person = c.maybe(.person)
            me = c.maybe(.me) ?? false
            askedAt = c.maybe(.askedAt) ?? ""
        }
    }

    let userBookId: UUID
    let owner: Person
    let book: SpaceBook
    let state: State
    let remindDays: Int?
    /// Date-only, YYYY-MM-DD.
    let dueOn: String?
    let withMe: Bool
    /// Who has it, when you may see that reader.
    let holder: Person?
    let percent: Double?
    let waiting: [Waiting]
    /// Your own request for it.
    let myRequest: UUID?
    let notNow: Bool
    var id: UUID { userBookId }

    /// Your place on the waitlist, from 1; nil when you aren't on it.
    var place: Int? { waiting.firstIndex(where: \.me).map { $0 + 1 } }
    /// It's with someone else, so it stands back a little on the shelf.
    var isAway: Bool { state != .home && !withMe }

    enum CodingKeys: String, CodingKey {
        case owner, book, state, holder, percent, waiting
        case userBookId = "user_book_id"
        case remindDays = "remind_days"
        case dueOn = "due_on"
        case withMe = "with_me"
        case myRequest = "my_request"
        case notNow = "not_now"
    }

    init(userBookId: UUID, owner: Person, book: SpaceBook, state: State = .home, remindDays: Int? = 28, dueOn: String? = nil, withMe: Bool = false,
         holder: Person? = nil, percent: Double? = nil, waiting: [Waiting] = [], myRequest: UUID? = nil, notNow: Bool = false) {
        self.userBookId = userBookId
        self.owner = owner
        self.book = book
        self.state = state
        self.remindDays = remindDays
        self.dueOn = dueOn
        self.withMe = withMe
        self.holder = holder
        self.percent = percent
        self.waiting = waiting
        self.myRequest = myRequest
        self.notNow = notNow
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userBookId = try c.decode(UUID.self, forKey: .userBookId)
        owner = try c.decode(Person.self, forKey: .owner)
        book = try c.decode(SpaceBook.self, forKey: .book)
        state = c.maybe(.state) ?? .home
        remindDays = c.maybe(.remindDays)
        dueOn = c.day(.dueOn)
        withMe = c.maybe(.withMe) ?? false
        holder = c.maybe(.holder)
        percent = c.maybe(.percent)
        waiting = c.rows(.waiting)
        myRequest = c.maybe(.myRequest)
        notNow = c.maybe(.notNow) ?? false
    }
}

/// A book out of copyright with a free edition, to send to a friend.
struct FreeToShareBook: Decodable, Identifiable, Hashable {
    let book: SpaceBook
    let ebook: Bool
    let audiobook: Bool
    var id: UUID { book.id }

    enum CodingKeys: String, CodingKey { case ebook, audiobook }

    init(book: SpaceBook, ebook: Bool = false, audiobook: Bool = false) {
        self.book = book
        self.ebook = ebook
        self.audiobook = audiobook
    }

    init(from decoder: Decoder) throws {
        book = try SpaceBook(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ebook = c.maybe(.ebook) ?? false
        audiobook = c.maybe(.audiobook) ?? false
    }

    /// "Ebook and audiobook".
    var formats: String { ebook && audiobook ? "Ebook and audiobook" : audiobook ? "Audiobook" : "Ebook" }
}

/// Reading what the database hands over: a value it can't make sense of is nil, never an error.
private extension KeyedDecodingContainer {
    func maybe<T: Decodable>(_ key: Key) -> T? { try? decodeIfPresent(T.self, forKey: key) }
    /// Words, or nil when there are none.
    func words(_ key: Key) -> String? {
        let text: String? = maybe(key)
        return text?.isEmpty == false ? text : nil
    }
    /// A YYYY-MM-DD day.
    func day(_ key: Key) -> String? { words(key).map { String($0.prefix(10)) } }
    /// The rows that can be drawn, without the ones that can't.
    func rows<T: Decodable>(_ key: Key) -> [T] {
        let all: [Lossy<T>]? = maybe(key)
        return (all ?? []).compactMap(\.value)
    }
}

/// Opens your friends' lending shelf.
struct LendingRoute: Hashable, Codable {}

/// Opens one friend's copy: who has it, who waits, and asking for it.
struct BorrowRoute: Hashable, Codable {
    let copyId: UUID
}

/// The Library's own Lending and Borrowed shelves: their groups, by the id of each entry in
/// your library. They come and go with what's in them, so they aren't shelves of yours to edit.
struct LoanShelf: Identifiable, Equatable {
    enum Kind: String, Codable { case lending, borrowed }

    struct Group: Identifiable, Equatable {
        let id: String
        let title: String
        let entryIds: [UUID]
    }

    let id: Kind
    let groups: [Group]
    let labels: [UUID: ShelfLabel]

    var name: String { id == .lending ? "Lending" : "Borrowed" }
    var entryIds: Set<UUID> { Set(groups.flatMap(\.entryIds)) }
}

/// What waits in Social's "For you": a request to answer, or a book that should go back soon.
enum LoanInboxItem: Identifiable, Hashable {
    case request(MyCopy, LoanRequest, more: Int)
    case giveBack(Borrowing)

    var id: UUID {
        switch self {
        case .request(_, let request, _): request.id
        case .giveBack(let loan): loan.id
        }
    }
}

enum Lending {
    // MARK: The words that stay the same wherever they show

    static let promise = "It is always your book. You say yes to each person, you can ask for it back at any time, and it comes to you before anyone waiting."
    static let privateBook = "This book is private, so friends can't see it or borrow it. Turn off Private to lend it."
    static let hiddenLibrary = "Your library is set to Only me, so friends won't see this until you share it in Settings."
    static let paperOnly = "For the paper book or comic on your shelf, not a file."
    static let free = "Out of copyright in the US, so there's no waiting and nothing to give back. Your friend gets a link to the free edition."
    static let saidNotNow = "Not now. They can ask again in two weeks."
    static let lentNow = "Friends can now borrow your paper copy"
    static let lentHidden = "On your lending shelf. Friends will see it once you share your library."
    static let emptyTitle = "Nothing to borrow yet"
    static let empty = "When a friend marks a paper book or comic they'd lend, it stands here. To lend one of yours, hold it in your Library and choose Lend this copy."

    // MARK: Days, places and names

    /// Today as YYYY-MM-DD in this phone's zone.
    static func today(_ now: Date = Date()) -> String { ClubGoal.today(now) }

    static func firstName(_ person: Person?, unknown: String = "A friend") -> String {
        person.map { Words.firstName($0.displayName) } ?? unknown
    }

    /// "Jan 9", with the year when it's far off. Both are YYYY-MM-DD.
    static func day(_ date: String, today: String) -> String {
        guard let short = DateFormatting.monthDay(date) else { return date }
        return date.prefix(4) == today.prefix(4) || date < BuddySchedule.addDays(today, 180) ? short : "\(short), \(date.prefix(4))"
    }

    /// "Asked Dec 24", in this phone's zone.
    static func asked(_ at: String, today: String) -> String? {
        Timestamp.date(at).map { "Asked \(day(Lending.today($0), today: today))" }
    }

    /// How long each reader has it: "4 weeks each".
    static func time(_ days: Int?) -> String { days.map { "\($0 / 7) weeks each" } ?? "No return date" }

    /// "Due back Jan 9", "Was due Jan 9", "No return date".
    static func dueLine(_ due: String?, today: String) -> String {
        guard let due else { return "No return date" }
        return due < today ? "Was due \(day(due, today: today))" : "Due back \(day(due, today: today))"
    }

    private static func waiting(_ n: Int) -> String { "\(n) waiting" }

    // MARK: Your copy

    /// The short answer on a book's "Lend this copy" row in More.
    static func rowValue(_ copy: MyCopy?) -> String {
        if let loan = copy?.loan { return "With \(firstName(loan.person))" }
        guard let copy, copy.on else { return "Off" }
        if copy.kept { return "Yours for now" }
        if let first = copy.waiting.first { return copy.waiting.count == 1 ? "\(firstName(first.person)) asked" : waiting(copy.waiting.count) }
        return "Friends can borrow it"
    }

    /// "Lend this copy" in the menu behind a book: lend it at once, or see how it's lent.
    struct MenuChoice: Equatable {
        /// On the lending shelf, or out with a friend.
        let on: Bool
        /// The short answer under it.
        let value: String
    }

    /// What the menu behind a book of yours offers. nil when there's no paper copy of yours to
    /// lend: a friend's copy, one you only want to read, an ebook or an audiobook. A copy that's
    /// already on the lending shelf keeps its row, whatever it is. A book's own Lend row is there
    /// for the rest.
    static func menuChoice(_ copy: MyCopy?, status: String, format: String?, borrowed: Bool) -> MenuChoice? {
        let paper = status != "want_to_read" && (format ?? "physical") == "physical"
        if copy == nil && (!paper || borrowed) { return nil }
        return MenuChoice(on: copy.map { $0.on || $0.loan != nil } ?? false, value: rowValue(copy))
    }

    /// "Priya is 34% in", or "Priya has it" when that's all you may know.
    static func holderLine(_ who: Person?, percent: Double?) -> String {
        guard let percent, percent > 0 else { return "\(firstName(who)) has it" }
        return percent >= 100 ? "\(firstName(who)) finished it" : "\(firstName(who)) is \(Percent.text(percent)) in"
    }

    /// Your own copy in the Library's Lending shelf: who has it and how far, or that it's home.
    static func label(_ copy: MyCopy, today: String) -> ShelfLabel {
        guard let loan = copy.loan else {
            let second = copy.kept ? "Yours for now" : copy.waiting.isEmpty ? "At home" : waiting(copy.waiting.count)
            return ShelfLabel(title: copy.book.title, second: .text(second))
        }
        let second: ShelfLabel.Second = if let percent = loan.percent, percent > 0 {
            .progress(percent)
        } else if let due = loan.dueOn, due >= today {
            .text("Back \(day(due, today: today))")
        } else {
            .text("With \(firstName(loan.person))")
        }
        return ShelfLabel(title: copy.book.title, second: second, who: loan.person)
    }

    // MARK: A book you borrowed

    /// How a borrowed book's card opens: whose it is and when it goes back.
    static func borrowedLine(_ loan: Borrowing, today: String) -> (title: String, detail: String?) {
        let owner = firstName(loan.owner)
        if loan.askedBack { return ("\(owner) asked for it back", loan.askBackNote.map { "“\($0)”" } ?? "Give it back when you next see each other.") }
        let due = loan.dueOn.map { $0 < today ? "Was due \(day($0, today: today))" : "Goes back by \(day($0, today: today))" }
        let parts = [due, loan.note.map { "“\($0)”" }].compactMap { $0 }
        return ("Borrowed from \(owner)", parts.isEmpty ? nil : parts.joined(separator: " · "))
    }

    static func canHaveMoreTime(_ loan: Borrowing, today: String) -> Bool {
        guard loan.status == .lent, !loan.askedBack, let due = loan.dueOn else { return false }
        return due <= BuddySchedule.addDays(today, LendingRules.moreTimeDays)
    }

    /// A borrowed book in the Library: whose it is and when it goes back.
    static func label(_ loan: Borrowing, today: String) -> ShelfLabel {
        let second = if loan.askedBack { "Asked back" } else if let due = loan.dueOn {
            due < today ? "Was due \(day(due, today: today))" : "By \(day(due, today: today))"
        } else { firstName(loan.owner) }
        return ShelfLabel(title: loan.book.title, second: .text(second), who: loan.owner)
    }

    // MARK: A friend's copy

    enum OfferAction: String { case ask = "Ask", join = "Join waitlist", see = "See", open = "Open" }

    /// A friend's copy as one offer: "Borrow Priya's copy", how things stand, and what the button does.
    static func offer(_ copy: FriendCopy, today: String) -> (title: String, detail: String, action: OfferAction) {
        let owner = firstName(copy.owner)
        if copy.withMe { return ("You have \(owner)'s copy", dueLine(copy.dueOn, today: today), .open) }
        if copy.myRequest != nil, let place = copy.place {
            let detail = place == 1 && copy.state == .home ? "Waiting for \(owner) to say yes" : "You're \(Competition.ordinal(place)) on the waitlist"
            return ("You asked for \(owner)'s copy", detail, .open)
        }
        let place: String
        switch copy.state {
        case .home: place = "At home now"
        case .kept: place = "\(owner) is keeping it for now"
        case .out:
            let due = copy.dueOn.flatMap { $0 >= today ? "due back \(day($0, today: today))" : nil }
            place = [holderLine(copy.holder, percent: copy.percent), due].compactMap { $0 }.joined(separator: ", ")
        }
        let line = copy.waiting.isEmpty ? nil : waiting(copy.waiting.count)
        return (
            "Borrow \(owner)'s copy",
            [place, line].compactMap { $0 }.joined(separator: " · "),
            copy.notNow ? .see : copy.state == .home && copy.waiting.isEmpty ? .ask : .join
        )
    }

    /// Who has it now, at the top of a copy's waitlist; nil while it's free to ask for.
    static func now(_ copy: FriendCopy, today: String) -> (person: Person?, title: String, detail: String)? {
        switch copy.state {
        case .home: return nil
        case .kept: return (copy.owner, "\(firstName(copy.owner)) has it now", "Keeping it for a while. You can still join the waitlist.")
        case .out:
            let due = copy.dueOn.flatMap { $0 >= today ? "due back \(day($0, today: today))" : nil }
            let place = copy.percent.flatMap { $0 > 0 && $0 < 100 ? "\(Percent.text($0)) in" : nil }
            let line = [place, due].compactMap { $0 }.joined(separator: ", ")
            return (copy.holder, "\(firstName(copy.holder)) has it now", line.isEmpty ? dueLine(nil, today: today) : line.prefix(1).uppercased() + line.dropFirst())
        }
    }

    /// The label under a friend's copy: whose it is, or who has it.
    static func label(_ copy: FriendCopy, today: String) -> ShelfLabel {
        let owner = firstName(copy.owner)
        let second: String
        if copy.withMe {
            second = "With you"
        } else if let place = copy.place {
            second = place == 1 && copy.state == .home ? "You asked" : "You're \(Competition.ordinal(place))"
        } else {
            switch copy.state {
            case .home: second = owner
            case .kept: second = "With \(owner)"
            case .out:
                if let holder = copy.holder {
                    second = "With \(firstName(holder))"
                } else if let due = copy.dueOn, due >= today {
                    second = "Back \(day(due, today: today))"
                } else {
                    second = "Lent out"
                }
            }
        }
        let who = copy.place != nil ? copy.owner : copy.withMe ? nil : copy.state == .out ? copy.holder : copy.owner
        return ShelfLabel(title: copy.book.title, second: .text(second), who: who)
    }

    struct FriendShelf: Identifiable, Equatable {
        let id: FriendCopy.State
        let title: String
        let copies: [FriendCopy]
    }

    /// The friends' lending shelf: what you can ask for now, then what's out (or kept) with its waitlist.
    static func shelves(_ copies: [FriendCopy]) -> [FriendShelf] {
        // With you first, then the ones you wait for.
        func rank(_ c: FriendCopy) -> Int { c.withMe ? 0 : c.myRequest != nil ? 1 : 2 }
        let away = copies.filter { $0.state != .home }
        return [
            FriendShelf(id: .home, title: "Ask to borrow", copies: copies.filter { $0.state == .home }),
            FriendShelf(id: .out, title: "Lent out", copies: (0 ... 2).flatMap { n in away.filter { rank($0) == n } }),
        ].filter { !$0.copies.isEmpty }
    }

    struct Lender: Identifiable, Equatable {
        let person: Person
        let count: Int
        var id: UUID { person.id }
    }

    /// The friends to choose from over the shelf, by name, with how many each would lend.
    static func friends(_ copies: [FriendCopy]) -> [Lender] {
        Dictionary(grouping: copies, by: \.owner.id).values
            .map { Lender(person: $0[0].owner, count: $0.count) }
            .sorted { $0.person.displayName.localizedCompare($1.person.displayName) == .orderedAscending }
    }

    /// The slim row on Social > Friends that opens the shelf.
    static func friendsRow(_ copies: [FriendCopy]) -> (title: String, detail: String) {
        let ready = copies.filter { $0.state == .home && $0.myRequest == nil }.count
        return (
            "Friends' lending shelf",
            ready > 0 ? "\(ready) you can borrow now" : copies.isEmpty ? "Borrow paper books and comics" : "\(copies.count) lent out, with a waitlist"
        )
    }

    // MARK: The Library's own shelves

    /// `entries` are your library's, by the book each one is. Empty shelves are left out, so a
    /// Library that lends nothing looks as it did.
    static func loanShelves(lending: [MyCopy], borrowing: [Borrowing], entries: [(id: UUID, bookId: UUID)], today: String) -> [LoanShelf] {
        let mine = Set(entries.map(\.id))
        let byBook = Dictionary(entries.map { ($0.bookId, $0.id) }, uniquingKeysWith: { first, _ in first })
        let copies = lending.filter { mine.contains($0.userBookId) }
        let held = borrowing.compactMap { loan -> (id: UUID, loan: Borrowing)? in
            guard loan.status == .lent, let id = loan.myBookId.flatMap({ byBook[$0] }) else { return nil }
            return (id, loan)
        }
        func groups(_ all: [(String, String, [UUID])]) -> [LoanShelf.Group] {
            all.filter { !$0.2.isEmpty }.map { LoanShelf.Group(id: $0.0, title: $0.1, entryIds: $0.2) }
        }
        return [
            LoanShelf(
                id: .lending,
                groups: groups([
                    ("loan-out", "With friends", copies.filter { $0.loan != nil }.map(\.userBookId)),
                    ("loan-home", "At home", copies.filter { $0.loan == nil }.map(\.userBookId)),
                ]),
                labels: Dictionary(copies.map { ($0.userBookId, label($0, today: today)) }, uniquingKeysWith: { first, _ in first })
            ),
            LoanShelf(
                id: .borrowed,
                groups: groups([("loan-with-me", "From friends", held.map(\.id))]),
                labels: Dictionary(held.map { ($0.id, label($0.loan, today: today)) }, uniquingKeysWith: { first, _ in first })
            ),
        ].filter { !$0.groups.isEmpty }
    }

    // MARK: Social's For you

    static func inbox(lending: [MyCopy], borrowing: [Borrowing], today: String) -> [LoanInboxItem] {
        // One row a copy: whoever asked first. Nothing to answer while it's out, or while you keep it.
        let requests = lending.compactMap { copy -> LoanInboxItem? in
            guard copy.on, copy.loan == nil, !copy.kept, let first = copy.waiting.first else { return nil }
            return .request(copy, first, more: copy.waiting.count - 1)
        }
        let soon = BuddySchedule.addDays(today, LendingRules.dueSoonDays)
        let back = borrowing.filter { $0.status == .lent && ($0.askedBack || ($0.dueOn.map { $0 <= soon } ?? false)) }
        return requests + back.map(LoanInboxItem.giveBack)
    }

    static func requestLine(_ request: LoanRequest, more: Int) -> String {
        "\(firstName(request.person)) would like to borrow it\(more > 0 ? ", and \(more) more waiting" : "")"
    }

    static func returnLine(_ loan: Borrowing, today: String) -> String {
        let owner = firstName(loan.owner)
        if loan.askedBack { return "\(owner) asked for it back" }
        guard let due = loan.dueOn else { return "Borrowed from \(owner)" }
        return due < today ? "Was due back to \(owner) \(day(due, today: today))" : "Goes back to \(owner) by \(day(due, today: today))"
    }

    // MARK: What the database refused

    /// Its own hint, or a plain "try again".
    static func problem(message: String?, hint: String?) -> String {
        if message?.hasPrefix("loan_") == true, let hint, !hint.isEmpty { return hint }
        return "That didn't go through. Try again."
    }
}
