#if DEBUG
import Foundation

/// A pretend computer with Book Worms at home on it (home-server/lend.mjs), and a pretend database
/// to go with it, for tests and the sample library. It is no stand-in for trying a real one before
/// a release (docs/release-checks.md).
///
///     -showcaseComputer on        yours is connected, and you share a book from it
///     -showcaseComputer away      the same, and it doesn't answer
///     -showcaseComputer borrowed  you have a clubmate's book
///     -showcaseComputer lentout   both copies of a book you share are out
///     -showcaseComputer off       the club doesn't lend books
///
/// Without any of them the club lends books and you have no computer.
final class SampleComputer: PlaceTransport, LendingDesk, @unchecked Sendable {
    struct Item {
        var key: String
        var title: String
        var author: String
        var format = PlaceBook.Format.ebook
        var files: [URL] = []
        /// Its name among the reader's iCloud books there.
        var copy: String?
        var size: Int64?
    }

    struct State {
        var items: [Item] = []
        /// What the database says.
        var mine = BookLending.Mine()
        var answers = true
        var isOnline = true
        var readsICloud = false
        var address = "http://192.168.1.20:13380"
        /// The tickets that open something now: "computer", or the loan's id.
        var tickets: [String: String] = [:]
        var given = 0
        /// The files behind the loans, by loan.
        var lent: [UUID: [URL]] = [:]
        /// The iCloud books put on it, by name.
        var copies: [String: Data] = [:]
        /// How much of a book one request may carry before it stops, for tests.
        var takesAtOnce = Int.max
        /// Which phones have each loan's file, as the database counts it.
        var phones: [UUID: Set<UUID>] = [:]
        /// "GET /books", in the order they came.
        var asked: [String] = []
        var pace = Duration.zero
    }

    private let lock = NSLock()
    private var state = State()

    var now: State {
        get { lock.withLock { state } }
        set { lock.withLock { state = newValue } }
    }

    // MARK: - The database

    private func online() throws { if !now.isOnline { throw URLError(.notConnectedToInternet) } }

    func fileLending() async throws -> BookLending.Mine {
        try online()
        return now.mine
    }

    func ticket(computer: UUID) async throws -> BookLending.Ticket? {
        try online()
        return now.mine.computers.contains { $0.id == computer } ? letIn(to: "computer") : nil
    }

    func ticket(loan: UUID, phone: UUID) async throws -> BookLending.Ticket? {
        try online()
        guard now.mine.loans.contains(where: { $0.id == loan && !$0.isOver(Date()) }) else { return nil }
        now.phones[loan, default: []].insert(phone)
        return letIn(to: loan.uuidString)
    }

    private func letIn(to what: String) -> BookLending.Ticket {
        lock.withLock {
            state.given += 1
            state.tickets["ticket-\(state.given)"] = what
            return BookLending.Ticket(ticket: "ticket-\(state.given)", address: state.address)
        }
    }

    func giveBack(loan: UUID, phone: UUID) async throws {
        try online()
        lock.withLock {
            state.phones[loan]?.remove(phone)
            if let index = state.mine.loans.firstIndex(where: { $0.id == loan }) { state.mine.loans[index].isOpen = false }
        }
    }

    func forget(computer: UUID) async throws {
        try online()
        lock.withLock { state.mine.computers.removeAll { $0.id == computer } }
    }

    // MARK: - The computer

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        return try answer(request)
    }

    func download(_ request: URLRequest, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> HTTPURLResponse {
        for part in 1 ... 4 {
            try await Task.sleep(for: now.pace)
            progress(Double(part) / 4)
        }
        let (data, response) = try answer(request)
        if response.statusCode == 200 { try data.write(to: file) }
        return response
    }

    private func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        let method = request.httpMethod ?? "GET"
        lock.withLock { self.state.asked.append("\(method) \(url.path)") }
        let state = now
        guard state.answers else { throw URLError(.cannotConnectToHost) }

        func say(_ status: Int, _ body: Any = [String: Any]()) throws -> (Data, HTTPURLResponse) {
            let data = try body as? Data ?? JSONSerialization.data(withJSONObject: body)
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else { throw URLError(.badServerResponse) }
            return (data, response)
        }
        func listed(_ files: [URL]) -> [String: Any] {
            ["files": files.enumerated().map { ["number": $0 + 1, "ext": $1.pathExtension, "size": CloudFiles.size(of: $1)] as [String: Any] }]
        }

        guard let ticket = request.value(forHTTPHeaderField: "Authorization")?.replacingOccurrences(of: "Bearer ", with: ""),
              let opens = state.tickets[ticket] else { return try say(401) }
        let steps = url.pathComponents.filter { $0 != "/" }

        // A borrower's ticket opens that one book.
        if let loan = UUID(uuidString: opens) {
            guard steps.count >= 2, steps[0] == "books", steps[1] == "borrowed", let files = state.lent[loan] else { return try say(404) }
            if steps.count == 2 { return try say(200, listed(files)) }
            guard let number = Int(steps[2]), files.indices.contains(number - 1) else { return try say(404) }
            return try say(200, Data(contentsOf: files[number - 1]))
        }

        if method == "GET", steps == ["books"] {
            let books = state.items.map { item -> [String: Any] in
                [
                    "key": item.key, "title": item.title, "authors": [item.author], "narrators": [String](), "isbn": NSNull(), "cataloged": true,
                    "format": item.format.rawValue, "size": item.size ?? item.files.reduce(0) { $0 + CloudFiles.size(of: $1) }, "copy": item.copy ?? NSNull(),
                ]
            } + state.copies.map { name, data in
                [
                    "key": "copy-\(name)", "title": name, "authors": [String](), "narrators": [String](), "isbn": NSNull(), "cataloged": false,
                    "format": "ebook", "size": data.count, "copy": name,
                ]
            }
            return try say(200, ["books": books, "readsICloud": state.readsICloud, "takesCopies": !state.readsICloud])
        }
        if steps.count >= 2, steps[0] == "books", let item = state.items.first(where: { $0.key == steps[1] }) {
            if steps.count == 2 { return try say(200, listed(item.files)) }
            guard let number = Int(steps[2]), item.files.indices.contains(number - 1) else { return try say(404) }
            return try say(200, Data(contentsOf: item.files[number - 1]))
        }
        if method == "PUT", steps.count == 2, steps[0] == "copies" {
            let asked = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard let from = asked.first(where: { $0.name == "from" })?.value.flatMap(Int.init) else { return try say(400) }
            let have = lock.withLock { () -> Int in
                var copy = self.state.copies[steps[1]] ?? Data()
                // Only what comes right after what is there.
                if from == copy.count, let body = request.httpBody { copy.append(body.prefix(state.takesAtOnce)) }
                self.state.copies[steps[1]] = copy
                return copy.count
            }
            return try say(200, ["have": have])
        }
        return try say(404)
    }

    // MARK: - The sample library's

    private static var wanted: String? { Showcase.argument("-showcaseComputer") }
    private static let id = ShowcaseFixtures.id(981)

    @MainActor
    static func store() -> BookLendingStore? {
        guard let defaults = UserDefaults(suiteName: "showcase-lending") else { return nil }
        defaults.removePersistentDomain(forName: "showcase-lending")
        let sample = SampleComputer()
        sample.now.pace = .milliseconds(400)
        let book = try? ShowcaseBook.download()
        let files = [book].compactMap { $0 }
        sample.now.items = [
            Item(key: "lantern", title: "The Lantern Keeper", author: "Mara Ellison", files: files), Item(key: "ember", title: "Ember Season", author: "Cal Whitmore", files: files),
            Item(key: "orchard", title: "The Glass Orchard", author: "Theo Vance", files: files), Item(key: "winter", title: "Winter Rooms", author: "Hana Voss", format: .audiobook, size: 312_000_000),
            Item(key: "harbor", title: "Night Harbor 003", author: "Ines Calder", format: .comic, size: 48_000_000),
        ]
        sample.now.answers = wanted != "away"
        // The database here is `rpc`, so its tickets are known from the start.
        sample.now.tickets = ["sample-computer": "computer", "sample-loan": loan.uuidString]
        sample.now.lent = [loan: files]
        return BookLendingStore(transport: sample, defaults: defaults)
    }

    private static let loan = ShowcaseFixtures.id(986)
    private static let shelf = Mutable()
    /// What changes while the sample library is open.
    private final class Mutable: @unchecked Sendable {
        let lock = NSLock()
        var hasLoan = SampleComputer.wanted == "borrowed"
        var copies = 2
    }

    /// The database's functions, with books of the sample club. Nil for one that isn't about this.
    static func rpc(_ name: String, params: [String: Any]) -> Any? {
        typealias F = ShowcaseFixtures
        let isMine = ["on", "away", "lentout"].contains(wanted)
        let (hasLoan, copies) = shelf.lock.withLock { (shelf.hasLoan, shelf.copies) }

        func person(_ n: Int, _ user: UUID, _ name: String, days: Double) -> [String: Any] {
            ["id": F.s(F.id(n)), "user_id": F.s(user), "name": name, "due_at": F.ahead(days: days), "recalled": false]
        }
        let out = wanted == "lentout" ? [person(991, F.leo, "Leo Martins", days: 6), person(992, F.ana, "Ana Reyes", days: 12)] : [person(991, F.leo, "Leo Martins", days: 6)]
        let free = max(0, copies - out.count)

        switch name {
        case "my_book_lending":
            var mine: [String: Any] = ["can_lend": wanted != "off", "servers": [Any](), "loans": [Any](), "lent": [Any]()]
            if isMine {
                mine["servers"] = [["id": F.s(id), "name": "Study computer", "reaches_out": true] as [String: Any]]
                mine["lent"] = [["book_id": F.s(F.ember), "format": "ebook", "copies": copies, "out": out.count, "back_by": F.ahead(days: 6), "loans": out] as [String: Any]]
            }
            if hasLoan {
                mine["loans"] = [[
                    "id": F.s(loan), "book_id": F.s(F.salt), "format": "ebook", "title": "Salt and Starlight", "authors": ["June Hartley"],
                    "owner_name": "Ana Reyes", "due_at": F.ahead(days: 20.5), "open": true,
                ] as [String: Any]]
            }
            return mine
        case "club_book_files":
            guard wanted != "off" else { return ["can_lend": false, "files": [Any]()] as [String: Any] }
            func file(_ n: Int, _ book: UUID, _ format: String, by owner: UUID, copies: Int, free: Int, back: Double? = nil) -> [String: Any] {
                [
                    "id": F.s(F.id(n)), "format": format, "copies": copies, "free": free, "owner_id": F.s(owner), "shared_at": F.ago(minutes: 600),
                    "back_by": back.map(F.ahead) ?? NSNull(), "my_loan": NSNull(), "loans": NSNull(),
                    "book": F.book(book).merging(["published_year": NSNull()] as [String: Any]) { _, new in new },
                ]
            }
            var salt = file(982, F.salt, "ebook", by: F.ana, copies: 1, free: hasLoan ? 0 : 1, back: hasLoan ? 20.5 : nil)
            if hasLoan { salt["my_loan"] = ["id": F.s(loan), "due_at": F.ahead(days: 20.5), "open": true] as [String: Any] }
            var files = [salt, file(983, F.tide, "audiobook", by: F.priya, copies: 2, free: 0, back: 6)]
            if isMine {
                var ember = file(984, F.ember, "ebook", by: F.me, copies: copies, free: free, back: 6)
                ember["loans"] = out
                files.append(ember)
            }
            return ["can_lend": true, "files": files] as [String: Any]
        case "start_book_server_code": return "K7MP3XWA"
        case "my_book_server_ticket": return ["ticket": "sample-computer", "address": "http://192.168.1.20:13380"]
        case "loan_ticket": return ["ticket": "sample-loan", "address": "http://192.168.1.20:13380"]
        case "borrow_book_file":
            shelf.lock.withLock { shelf.hasLoan = true }
            return F.s(loan)
        case "return_book_file":
            shelf.lock.withLock { shelf.hasLoan = false }
            return NSNull()
        case "set_shared_copies":
            if let new = params["p_copies"] as? Int { shelf.lock.withLock { shelf.copies = new } }
            return NSNull()
        case "share_book_file": return F.s(F.id(985))
        case "recall_book_file", "stop_sharing_file", "forget_book_server": return NSNull()
        default: return nil
        }
    }
}
#endif
