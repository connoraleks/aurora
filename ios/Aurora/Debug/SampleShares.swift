#if DEBUG
import Foundation

/// A pretend iCloud for the books members share with a club (`CloudShares`), and a pretend database
/// to go with it, for tests and the sample library. It is no stand-in for trying the real one with
/// two Apple accounts before a release (docs/release-checks.md).
///
///     -showcaseLending on        you share a book that is asked for
///     -showcaseLending sharing   the same, and another is on its way to your iCloud
///     -showcaseLending allowed   a clubmate said yes to taking their book offline
///     -showcaseLending borrowed  you have that book offline
///     -showcaseLending lentout   a book you share is offline, on a clubmate's phone
///     -showcaseLending off       the club doesn't lend books
///
/// Without any of them the club lends books and you share none.
final class SampleShares: BookCloud, LendingDesk, @unchecked Sendable {
    struct State {
        /// What the database says.
        var mine = BookLending.Mine()
        var isOnline = true
        /// What iCloud has against everything it is asked.
        var trouble: CloudProblem?
        /// The files of the clubmates' books, by the book's id.
        var shared: [UUID: [URL]] = [:]
        /// How big their pieces are.
        var piece = SharedCopy.piece
        /// What the database says about a book instead of giving a copy of it, or letting it stay open.
        var refuses: [UUID: BookLending.Answer] = [:]
        /// The copy it gives instead of a taken one: another member's of the same book, and whose.
        var instead: [UUID: (file: UUID, owner: String)] = [:]
        /// The books that are open, as the database counts them.
        var open: Set<UUID> = []
        /// The books whose owner said yes to taking them offline, and until when that would be.
        var allowed: [UUID: String] = [:]
        var saved: Set<UUID> = []
        /// How often it was told that a book is still open.
        var beats = 0
        /// The reader's own copies in their iCloud, piece by piece, and since when each is there.
        var pieces: [UUID: [Data]] = [:]
        var since: [UUID: Date] = [:]
        /// iCloud has room for so many more pieces.
        var room = Int.max
        /// Which pieces of clubmates' books were asked for, in the order they were.
        var asked: [ClosedRange<Int64>] = []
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

    /// A copy, with the way in to a clubmate's.
    func openFile(_ file: UUID, phone: UUID) async throws -> BookLending.Answer {
        try online()
        if let no = now.refuses[file] { return no }
        if let other = now.instead[file] {
            lock.withLock { _ = state.open.insert(other.file) }
            return BookLending.Answer(isOpen: true, address: address(of: other.file), fileId: other.file, owner: other.owner)
        }
        if !now.saved.contains(file) { lock.withLock { _ = state.open.insert(file) } }
        return BookLending.Answer(isOpen: true, address: address(of: file))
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

    func takeOffline(_ file: UUID, phone: UUID) async throws -> BookLending.Answer {
        try online()
        guard let until = now.allowed[file] else { return BookLending.Answer(isOpen: false, why: .notAllowed) }
        lock.withLock {
            state.saved.insert(file)
            state.mine.offline = [BookLending.Offline(fileId: file, phone: phone, until: until, keep: true)]
        }
        return BookLending.Answer(isOpen: true, address: address(of: file))
    }

    func giveBack(_ file: UUID, phone: UUID) async throws {
        try online()
        lock.withLock {
            state.saved.remove(file)
            state.mine.offline.removeAll { $0.fileId == file && $0.phone == phone }
        }
    }

    func shareFile(_ book: BookLending.Sharing, at address: URL) async throws {
        try online()
        lock.withLock {
            let new = BookLending.Lent(fileId: UUID(), cloudKey: book.key, bookId: book.bookId, format: book.format, readers: [])
            state.mine.lent = state.mine.lent.filter { $0.bookId != book.bookId || $0.format != book.format } + [new]
        }
    }

    func sharedBooks() async throws -> [BookLending.SharedBook] {
        try online()
        return now.mine.lent.map { .init(id: $0.fileId, title: "Dune", format: $0.format, clubs: ["The Night Owls"], paused: nil) }
    }

    func stopSharing(file: UUID, clubId: UUID?) async throws {
        try online()
        lock.withLock { state.mine.lent.removeAll { $0.fileId == file } }
    }

    // MARK: - iCloud

    private static let front = "https://www.icloud.com/share/"

    /// Nil for a book of the reader's own.
    private func address(of file: UUID) -> URL? { now.shared[file] == nil ? nil : URL(string: Self.front + file.uuidString) }

    private func answers() throws {
        try Task.checkCancellation()
        if let trouble = now.trouble { throw trouble }
    }

    func put(_ files: [URL], as key: UUID, by reader: UUID, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try answers()
        let piece = Int(now.piece)
        let all = try files.flatMap { file in
            let data = try Data(contentsOf: file)
            return stride(from: 0, to: data.count, by: piece).map { data.subdata(in: $0 ..< min(data.count, $0 + piece)) }
        }
        lock.withLock { if state.since[key] == nil { (state.pieces[key], state.since[key]) = ([], Date()) } }
        progress(Double(now.pieces[key]?.count ?? 0) / Double(all.count))
        for next in (now.pieces[key]?.count ?? 0) ..< all.count {
            try await Task.sleep(for: now.pace)
            try answers()
            guard now.room > 0 else { throw CloudProblem.full }
            lock.withLock {
                state.room -= 1
                state.pieces[key]?.append(all[next])
            }
            progress(Double(next + 1) / Double(all.count))
        }
        guard let address = URL(string: Self.front + key.uuidString) else { throw CloudProblem.troubled }
        return address
    }

    func kept(by reader: UUID) async throws -> [UUID: Date] {
        try answers()
        return now.since
    }

    func remove(_ key: UUID, by reader: UUID) async throws {
        try answers()
        lock.withLock { (state.pieces[key], state.since[key]) = (nil, nil) }
    }

    func join(_ address: URL) async throws -> SharedCopy {
        try answers()
        guard let id = UUID(uuidString: address.lastPathComponent), let files = now.shared[id] else { throw CloudProblem.gone }
        let about = files.map { SharedCopy.File(ext: $0.pathExtension, size: CloudFiles.size(of: $0)) }
        return SharedCopy(files: about, piece: now.piece) { [self] file, pieces, done in
            // At once, for the thread that waits for it.
            done(Result {
                lock.withLock { state.asked.append(pieces) }
                if let trouble = now.trouble { throw trouble }
                guard now.shared[id] != nil else { throw CloudProblem.gone }
                let data = try Data(contentsOf: files[file]), piece = Int(now.piece)
                return data.subdata(in: Int(pieces.lowerBound) * piece ..< min(data.count, (Int(pieces.upperBound) + 1) * piece))
            })
        }
    }

    // MARK: - The sample library's

    private static var wanted: String? { Showcase.argument("-showcaseLending") }

    @MainActor
    static func store() -> BookLendingStore? {
        guard let defaults = UserDefaults(suiteName: "showcase-lending") else { return nil }
        defaults.removePersistentDomain(forName: "showcase-lending")
        defaults.set(phone.uuidString, forKey: "lending.phone")
        let sample = SampleShares()
        sample.now.pace = .seconds(1)
        sample.now.shared = [salt: [try? ShowcaseBook.download()].compactMap { $0 }]
        if wanted == "sharing", let file = try? JSONEncoder().encode([onItsWay]) {
            defaults.set(file, forKey: "lending.sharing.\(ShowcaseFixtures.me.uuidString)")
            // Slow enough to look at.
            sample.now.piece = 100
            sample.now.pace = .seconds(3)
            sample.now.pieces = [onItsWay.key: Array(repeating: Data(), count: 80)]
            sample.now.since = [onItsWay.key: Date()]
        }
        // The database here is `rpc`.
        return BookLendingStore(cloud: sample, defaults: defaults)
    }

    /// Your own book, going to your iCloud.
    private static let onItsWay = BookLending.Sharing(id: ShowcaseFixtures.id(987), key: ShowcaseFixtures.id(988), file: ShowcaseBook.id, title: ShowcaseFixtures.lanternTitle,
                                                      clubId: ShowcaseFixtures.club, bookId: ShowcaseFixtures.lantern, format: .ebook)

    /// Ana's book, and this phone.
    private static let salt = ShowcaseFixtures.id(982), phone = ShowcaseFixtures.id(986)
    private static let shelf = Mutable()
    /// What changes while the sample library is open.
    private final class Mutable: @unchecked Sendable {
        let lock = NSLock()
        var isOffline = SampleShares.wanted == "borrowed"
        /// What you asked Ana, and her answer.
        var request: [String: Any]? = SampleShares.wanted == "allowed" ? ["days": 3, "status": "allowed"] : nil
        /// What Priya asks you.
        var isAsked = SampleShares.wanted != "lentout"
        var priyaHasIt = false
        var hasStopped = false
    }

    /// The database's functions, with books of the sample club. Nil for one that isn't about this.
    static func rpc(_ name: String, params: [String: Any]) -> Any? {
        shelf.lock.withLock { answer(name, params: params, shelf) }
    }

    private static func answer(_ name: String, params: [String: Any], _ shelf: Mutable) -> Any? {
        typealias F = ShowcaseFixtures
        let isMine = ["on", "sharing", "lentout"].contains(wanted)
        let isSalt = (params["p_file"] as? String).flatMap { UUID(uuidString: $0) } == salt
        let myDays = F.ahead(days: 2.5)

        func reader(_ user: UUID, _ name: String, offline days: Double? = nil) -> [String: Any] {
            ["user_id": F.s(user), "name": name, "offline_until": days.map(F.ahead) ?? NSNull(), "wanted": false]
        }
        let mine = [shelf.priyaHasIt ? reader(F.priya, "Priya Shah", offline: 3) : reader(F.leo, "Leo Martins", offline: wanted == "lentout" ? 2 : nil)]

        func open(_ hasAddress: Bool) -> [String: Any] { ["open": true, "url": hasAddress ? front + salt.uuidString : NSNull()] }

        switch name {
        case "my_book_lending":
            var answer: [String: Any] = ["can_lend": wanted != "off", "offline": [Any](), "lent": [Any]()]
            if isMine {
                answer["lent"] = [[
                    "file_id": F.s(F.id(984)), "cloud_key": F.s(F.id(981)), "book_id": F.s(F.ember), "format": "ebook", "readers": mine,
                ] as [String: Any]]
            }
            if shelf.isOffline { answer["offline"] = [["file_id": F.s(salt), "phone": F.s(phone), "until": myDays, "keep": true] as [String: Any]] }
            return answer
        case "my_shared_books":
            guard isMine, !shelf.hasStopped else { return [Any]() }
            return [
                ["id": F.s(F.id(984)), "title": F.book(F.ember)["title"] ?? "", "format": "ebook", "clubs": ["The Night Owls"], "paused": NSNull()] as [String: Any],
                ["id": F.s(F.id(985)), "title": F.book(F.tide)["title"] ?? "", "format": "audiobook", "clubs": ["Sunday Mysteries", "The Night Owls"], "paused": "private"] as [String: Any],
            ]
        case "club_book_files":
            guard wanted != "off" else { return ["can_lend": false, "files": [Any]()] as [String: Any] }
            func file(_ id: UUID, _ book: UUID, _ format: String, by owner: UUID, readers: [[String: Any]]) -> [String: Any] {
                [
                    "id": F.s(id), "format": format, "free": readers.isEmpty, "owner_id": F.s(owner), "shared_at": F.ago(minutes: 600),
                    "readers": readers, "my_request": NSNull(), "requests": NSNull(),
                    "book": F.book(book).merging(["published_year": NSNull()] as [String: Any]) { _, new in new },
                ]
            }
            var anas = file(salt, F.salt, "ebook", by: F.ana, readers: shelf.isOffline ? [reader(F.me, "You", offline: 2.5)] : [])
            if let request = shelf.request { anas["my_request"] = request }
            // Each member who shares a book adds a copy of it.
            var files = [
                anas,
                file(F.id(989), F.salt, "ebook", by: F.leo, readers: [reader(F.priya, "Priya Shah")]),
                file(F.id(983), F.tide, "audiobook", by: F.priya, readers: [reader(F.leo, "Leo Martins")]),
                file(F.id(990), F.tide, "audiobook", by: F.leo, readers: [reader(F.ana, "Ana Reyes", offline: 3)]),
            ]
            if isMine {
                var ember = file(F.id(984), F.ember, "ebook", by: F.me, readers: mine)
                ember["requests"] = shelf.isAsked ? [["id": F.s(F.id(991)), "user_id": F.s(F.priya), "name": "Priya Shah", "days": 3] as [String: Any]] : [Any]()
                files.append(ember)
                if wanted != "lentout" { files.append(file(F.id(992), F.ember, "ebook", by: F.ana, readers: [])) }
            }
            return ["can_lend": true, "files": files] as [String: Any]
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
        case "share_book_file": return F.s(F.id(985))
        case "stop_sharing_file":
            shelf.hasStopped = true
            return NSNull()
        case "close_book_file", "ask_for_file_back": return NSNull()
        default: return nil
        }
    }
}
#endif
