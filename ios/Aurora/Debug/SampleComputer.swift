#if DEBUG
import Foundation

/// A pretend computer with Book Worms at home on it (home-server/lend.mjs), and a pretend database
/// to go with it, for tests and the sample library. It is no stand-in for trying a real one before
/// a release (docs/release-checks.md).
///
///     -showcaseComputer on        yours is connected, and you share a book from it that is asked for
///     -showcaseComputer away      the same, and it doesn't answer
///     -showcaseComputer allowed   a clubmate said yes to taking their book offline
///     -showcaseComputer borrowed  you have that book offline
///     -showcaseComputer lentout   both copies of a book you share are offline, on clubmates' phones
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
        /// The tickets that open something now: "computer", or a clubmate's book by its id.
        var tickets: [String: String] = [:]
        var given = 0
        /// The files of the clubmates' books, by the book's id.
        var shared: [UUID: [URL]] = [:]
        /// What the database says about a book instead of giving a copy of it, or letting it stay open.
        var refuses: [UUID: BookLending.Answer] = [:]
        /// The books that are open, as the database counts them.
        var open: Set<UUID> = []
        /// Until when a book may be taken offline, by its owner's yes.
        var allowed: [UUID: String] = [:]
        /// The books whose file is on a phone, as the database counts them.
        var saved: Set<UUID> = []
        /// How often it was told that a book is still open.
        var beats = 0
        /// The iCloud books put on it, by name.
        var copies: [String: Data] = [:]
        /// How much of a book one request may carry before it stops, for tests.
        var takesAtOnce = Int.max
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

    /// A copy, with a way in to a clubmate's.
    func openFile(_ file: UUID, phone: UUID) async throws -> BookLending.Answer {
        try online()
        if let no = now.refuses[file] { return no }
        lock.withLock { _ = state.open.insert(file) }
        return BookLending.Answer(isOpen: true, wayIn: now.shared[file] == nil ? nil : letIn(to: file.uuidString))
    }

    func keepOpen(_ file: UUID, phone: UUID) async throws -> BookLending.Answer {
        try online()
        lock.withLock { state.beats += 1 }
        guard let no = now.refuses[file] else { return BookLending.Answer(isOpen: true) }
        lock.withLock { _ = state.open.remove(file) }
        return no
    }

    func closeFile(_ file: UUID, phone: UUID) async throws {
        try online()
        lock.withLock { _ = state.open.remove(file) }
    }

    func ticket(file: UUID, phone: UUID) async throws -> BookLending.Ticket? {
        try online()
        return now.open.contains(file) || now.saved.contains(file) ? letIn(to: file.uuidString) : nil
    }

    func takeOffline(_ file: UUID, phone: UUID) async throws -> BookLending.Answer {
        try online()
        guard let until = now.allowed[file] else { return BookLending.Answer(isOpen: false, why: .notAllowed) }
        lock.withLock {
            state.saved.insert(file)
            state.mine.offline = [BookLending.Offline(fileId: file, phone: phone, until: until, keep: true)]
        }
        return BookLending.Answer(isOpen: true, wayIn: letIn(to: file.uuidString))
    }

    private func letIn(to what: String) -> BookLending.Ticket {
        lock.withLock {
            state.given += 1
            state.tickets["ticket-\(state.given)"] = what
            return BookLending.Ticket(ticket: "ticket-\(state.given)", address: state.address)
        }
    }

    func giveBack(_ file: UUID, phone: UUID) async throws {
        try online()
        lock.withLock {
            state.saved.remove(file)
            state.mine.offline.removeAll { $0.fileId == file && $0.phone == phone }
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

    /// At once, for the thread that waits for it.
    func send(_ request: URLRequest, done: @escaping @Sendable (Result<(Data, HTTPURLResponse), Error>) -> Void) {
        done(Result { try answer(request) })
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

        // A borrower's ticket opens that one book, and what they ask of it.
        if let book = UUID(uuidString: opens) {
            guard steps.count >= 2, steps[0] == "books", steps[1] == "borrowed", let files = state.shared[book] else { return try say(404) }
            if steps.count == 2 { return try say(200, listed(files)) }
            guard let number = Int(steps[2]), files.indices.contains(number - 1) else { return try say(404) }
            let data = try Data(contentsOf: files[number - 1])
            guard let range = request.value(forHTTPHeaderField: "Range") else { return try say(200, data) }
            let ends = range.replacingOccurrences(of: "bytes=", with: "").split(separator: "-").compactMap { Int($0) }
            guard ends.count == 2, ends[0] <= ends[1], ends[1] < data.count else { return try say(416) }
            return try say(206, data.subdata(in: ends[0] ..< ends[1] + 1))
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
        defaults.set(phone.uuidString, forKey: "lending.phone")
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
        sample.now.tickets = ["sample-computer": "computer", "sample-book": salt.uuidString]
        sample.now.shared = [salt: files]
        return BookLendingStore(transport: sample, defaults: defaults)
    }

    /// Ana's book, and this phone.
    private static let salt = ShowcaseFixtures.id(982), phone = ShowcaseFixtures.id(986)
    private static let shelf = Mutable()
    /// What changes while the sample library is open.
    private final class Mutable: @unchecked Sendable {
        let lock = NSLock()
        var isOffline = SampleComputer.wanted == "borrowed"
        /// What you asked Ana, and her answer.
        var request: [String: Any]? = SampleComputer.wanted == "allowed" ? ["days": 3, "status": "allowed"] : nil
        var copies = 2
        /// What Priya asks you.
        var isAsked = SampleComputer.wanted != "lentout"
        var priyaHasIt = false
    }

    /// The database's functions, with books of the sample club. Nil for one that isn't about this.
    static func rpc(_ name: String, params: [String: Any]) -> Any? {
        shelf.lock.withLock { answer(name, params: params, shelf) }
    }

    private static func answer(_ name: String, params: [String: Any], _ shelf: Mutable) -> Any? {
        typealias F = ShowcaseFixtures
        let isMine = ["on", "away", "lentout"].contains(wanted)
        let isSalt = (params["p_file"] as? String).flatMap { UUID(uuidString: $0) } == salt
        let myDays = F.ahead(days: 2.5)

        func reader(_ user: UUID, _ name: String, offline days: Double? = nil) -> [String: Any] {
            ["user_id": F.s(user), "name": name, "offline_until": days.map(F.ahead) ?? NSNull(), "wanted": false]
        }
        var mine = wanted == "lentout" ? [reader(F.leo, "Leo Martins", offline: 2), reader(F.ana, "Ana Reyes", offline: 6)] : [reader(F.leo, "Leo Martins")]
        if shelf.priyaHasIt { mine.append(reader(F.priya, "Priya Shah", offline: 3)) }

        func open(_ wayIn: Bool) -> [String: Any] {
            ["open": true, "way_in": wayIn ? ["ticket": "sample-book", "address": "http://192.168.1.20:13380"] as [String: Any] : NSNull()]
        }

        switch name {
        case "my_book_lending":
            var answer: [String: Any] = ["can_lend": wanted != "off", "servers": [Any](), "offline": [Any](), "lent": [Any]()]
            if isMine {
                answer["servers"] = [["id": F.s(id), "name": "Study computer", "reaches_out": true] as [String: Any]]
                answer["lent"] = [[
                    "file_id": F.s(F.id(984)), "server_id": F.s(id), "file_key": "ember", "book_id": F.s(F.ember), "format": "ebook", "copies": shelf.copies, "readers": mine,
                ] as [String: Any]]
            }
            if shelf.isOffline { answer["offline"] = [["file_id": F.s(salt), "phone": F.s(phone), "until": myDays, "keep": true] as [String: Any]] }
            return answer
        case "club_book_files":
            guard wanted != "off" else { return ["can_lend": false, "files": [Any]()] as [String: Any] }
            func file(_ id: UUID, _ book: UUID, _ format: String, by owner: UUID, copies: Int, readers: [[String: Any]]) -> [String: Any] {
                [
                    "id": F.s(id), "format": format, "copies": copies, "free": max(0, copies - readers.count), "owner_id": F.s(owner), "shared_at": F.ago(minutes: 600),
                    "readers": readers, "my_request": NSNull(), "requests": NSNull(),
                    "book": F.book(book).merging(["published_year": NSNull()] as [String: Any]) { _, new in new },
                ]
            }
            var anas = file(salt, F.salt, "ebook", by: F.ana, copies: 1, readers: shelf.isOffline ? [reader(F.me, "You", offline: 2.5)] : [])
            if let request = shelf.request { anas["my_request"] = request }
            var files = [anas, file(F.id(983), F.tide, "audiobook", by: F.priya, copies: 2, readers: [reader(F.leo, "Leo Martins"), reader(F.ana, "Ana Reyes", offline: 3)])]
            if isMine {
                var ember = file(F.id(984), F.ember, "ebook", by: F.me, copies: shelf.copies, readers: mine)
                ember["requests"] = shelf.isAsked ? [["id": F.s(F.id(991)), "user_id": F.s(F.priya), "name": "Priya Shah", "days": 3] as [String: Any]] : [Any]()
                files.append(ember)
            }
            return ["can_lend": true, "files": files] as [String: Any]
        case "start_book_server_code": return "K7MP3XWA"
        case "my_book_server_ticket": return ["ticket": "sample-computer", "address": "http://192.168.1.20:13380"]
        case "book_file_ticket": return ["ticket": "sample-book", "address": "http://192.168.1.20:13380"]
        case "open_book_file": return open(isSalt)
        case "keep_book_open": return open(false)
        case "take_book_offline":
            shelf.isOffline = true
            shelf.request = nil
            return open(true)
        case "return_book_file":
            shelf.isOffline = false
            return NSNull()
        case "ask_for_offline":
            shelf.request = ["days": params["p_days"] as? Int ?? 3, "status": "asked"]
            return NSNull()
        case "cancel_offline_request":
            shelf.request = nil
            return NSNull()
        case "answer_offline_request":
            shelf.isAsked = false
            shelf.priyaHasIt = params["p_yes"] as? Bool == true
            return NSNull()
        case "set_shared_copies":
            if let new = params["p_copies"] as? Int { shelf.copies = new }
            return NSNull()
        case "share_book_file": return F.s(F.id(985))
        case "close_book_file", "ask_for_file_back", "stop_sharing_file", "forget_book_server": return NSNull()
        default: return nil
        }
    }
}
#endif
