import Foundation
import Observation

/// The reader's own computer with Book Worms at home on it (home-server/), as a place. Unlike the
/// others it belongs to their account: it is what their clubs borrow from (`BookLendingStore`).
@MainActor
@Observable
final class MyComputer: FetchingPlace {
    let id: UUID
    private(set) var reach = PlaceReach.unknown
    private(set) var books: [PlaceBook] = []
    fileprivate(set) var about: BookLending.Computer
    /// The iCloud books it has, by the name they have there.
    private(set) var copies: [String: Int64] = [:]
    /// Those of its books that are in the reader's iCloud too: their names there, by `PlaceBook.id`.
    private(set) var cloudNames: [String: String] = [:]
    /// It gets them from iCloud by itself.
    private(set) var readsICloud = false
    private var takesCopies = false
    /// Books on their way there from iCloud: how many are done, of how many.
    private(set) var copying: (done: Int, of: Int)?
    /// Books it has no way of taking now, until it is asked again.
    private(set) var notCopied = 0

    @ObservationIgnored private let client: ComputerClient
    @ObservationIgnored private let letGo: (UUID) -> Void
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var copyingTask: Task<Void, Never>?

    init(_ about: BookLending.Computer, desk: LendingDesk, transport: PlaceTransport, letGo: @escaping (UUID) -> Void) {
        id = about.id
        self.about = about
        self.letGo = letGo
        client = ComputerClient(.computer, transport: transport) { [id = about.id] in try await desk.ticket(computer: id) }
    }

    var key: PlaceKey { PlaceKey(kind: .computer, id: id) }
    var name: String { about.name }

    func refresh() async {
        if let asking { return await asking.value }
        let task = Task {
            // Here, and not once it is awaited: whoever waited too may ask again before that.
            defer { asking = nil }
            do {
                let found = try await client.books()
                reach = .ready
                readsICloud = found.readsICloud
                takesCopies = found.takesCopies
                copies = Dictionary(found.books.compactMap { book in book.copy.map { ($0, book.size) } }, uniquingKeysWith: { first, _ in first })
                let key = key
                cloudNames = Dictionary(found.books.compactMap { book in book.copy.map { (key.ref(book.key), $0) } }, uniquingKeysWith: { first, _ in first })
                books = found.books.map { book in
                    // One that is in the reader's iCloud too is in their files already.
                    PlaceBook(id: key.ref(book.key), title: book.title, authors: book.authors, isbn13: ISBN.isbn13(from: book.isbn), format: book.format,
                              size: book.size, narrators: book.narrators, isCataloged: book.cataloged && book.copy == nil)
                }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            } catch {
                note(error)
            }
        }
        asking = task
        await task.value
    }

    private func note(_ error: Error) {
        if let trouble = (error as? ComputerProblem)?.trouble {
            reach = .away(trouble)
        } else if reach == .unknown, !(error is CancellationError) {
            reach = .away(.notAnswering)
        }
    }

    func fetch(_ book: PlaceBook, into folder: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> FetchedBook {
        do {
            let fetched = try await client.fetch(book, key: book.inside, into: folder, progress: progress)
            reach = .ready
            return fetched
        } catch {
            note(error)
            throw error
        }
    }

    func disconnect() {
        asking?.cancel()
        stopCopying()
        letGo(id)
    }

    // MARK: - iCloud books

    /// Sends it the iCloud books it doesn't have, one after the other. It only ever adds: a book
    /// taken out of iCloud stays on the computer until it is deleted there.
    func copyBooks(from cloud: CloudLibrary) {
        guard copyingTask == nil, takesCopies, !readsICloud, reach == .ready else { return }
        copyingTask = Task { [weak self] in
            await self?.copyAll(from: cloud)
            self?.copying = nil
            self?.copyingTask = nil
        }
    }

    func stopCopying() { copyingTask?.cancel() }

    private func copyAll(from cloud: CloudLibrary) async {
        // The app may have just opened: iCloud can still be answering.
        for _ in 0 ..< 30 where cloud.isOn && cloud.listing == nil { try? await Task.sleep(for: .seconds(1)) }
        guard cloud.isOn, let listing = cloud.listing, !Task.isCancelled else { return }
        notCopied = 0
        let waiting = BookLending.toCopy(listing.books, have: copies)
        for (index, file) in waiting.enumerated() {
            guard cloud.isOn, !Task.isCancelled else { return }
            copying = (index, waiting.count)
            do {
                let name = BookLending.copyName(file.path)
                try await cloud.withCopy(of: file) { [client] copy in try await client.put(copy, as: name) }
                copies[name] = file.size
            } catch is CancellationError {
                return
            } catch {
                // Off, or not on Wi-Fi: the others won't go either.
                if (error as? ComputerProblem)?.trouble != nil {
                    notCopied = waiting.count - index
                    return
                }
                notCopied += 1
            }
        }
    }
}

/// The books the reader borrowed from their clubs, as a place. Each comes from its owner's computer
/// and leaves this device, file and all, when its time is up.
@MainActor
@Observable
final class LoanPlace: FetchingPlace {
    fileprivate(set) var loans: [BookLending.Loan] = []
    @ObservationIgnored private let transport: PlaceTransport
    @ObservationIgnored fileprivate var ask: ((UUID) async throws -> BookLending.Ticket?)?

    fileprivate init(transport: PlaceTransport) { self.transport = transport }

    let key = PlaceKey.loans
    let name = "Borrowed books"
    let reach = PlaceReach.ready

    var books: [PlaceBook] {
        loans.filter { !$0.isOver(Date()) }.map(book)
    }

    func book(_ loan: BookLending.Loan) -> PlaceBook {
        PlaceBook(id: key.ref(loan.id.uuidString), title: loan.title, authors: loan.authors, format: loan.format, isCataloged: true)
    }

    func refresh() async {}

    func fetch(_ book: PlaceBook, into folder: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> FetchedBook {
        guard let id = UUID(uuidString: book.inside), let ask else { throw ComputerProblem.letGo(.loan) }
        let client = ComputerClient(.loan, transport: transport) { try await ask(id) }
        // Its ticket opens this one book, whatever it is called there.
        return try await client.fetch(book, key: "borrowed", into: folder, progress: progress)
    }

    func disconnect() {}
}

/// What the reader lends and borrows: their computers, the books that are out, and the ones they
/// have from others. The database decides; this keeps to it, and to the last thing it said when
/// there is no connection.
@MainActor
@Observable
final class BookLendingStore {
    private(set) var mine = BookLending.Mine()
    private(set) var computers: [MyComputer] = []
    let loans: LoanPlace

    @ObservationIgnored private var desk: LendingDesk?
    @ObservationIgnored private var reader: UUID?
    @ObservationIgnored private weak var library: LibraryStore?
    @ObservationIgnored private let transport: PlaceTransport
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// Books that are gone from this device, for the database to hear about.
    private var givingBack: Set<UUID> {
        get { Set((backKey.flatMap(defaults.stringArray) ?? []).compactMap { UUID(uuidString: $0) }) }
        set { if let backKey { defaults.set(newValue.map(\.uuidString).sorted(), forKey: backKey) } }
    }
    private var backKey: String? { reader.map { "lending.back.\($0.uuidString)" } }

    init(transport: PlaceTransport = PlaceNetwork.shared, defaults: UserDefaults = .standard) {
        self.transport = transport
        self.defaults = defaults
        loans = LoanPlace(transport: transport)
        loans.ask = { [weak self] loan in
            guard let self, let desk = self.desk else { throw ComputerProblem.notAnswering(.loan) }
            return try await desk.ticket(loan: loan, phone: self.phone)
        }
    }

    /// Tells this device from the reader's others, and nothing about it.
    private var phone: UUID {
        if let kept = defaults.string(forKey: "lending.phone").flatMap({ UUID(uuidString: $0) }) { return kept }
        let new = UUID()
        defaults.set(new.uuidString, forKey: "lending.phone")
        return new
    }

    private struct Kept: Codable {
        let reader: UUID
        let mine: BookLending.Mine
    }

    func connect(library: LibraryStore, reader: UUID, desk: LendingDesk?) {
        self.library = library
        self.desk = desk
        guard self.reader != reader else { return }
        self.reader = reader
        let kept = defaults.data(forKey: "lending.mine").flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }
        take(kept.flatMap { $0.reader == reader ? $0.mine : nil } ?? BookLending.Mine())
        tidy()
    }

    /// Signed out: what is borrowed belongs to the account, and stays closed until it is back.
    func disconnect() {
        asking?.cancel()
        reader = nil
        desk = nil
        take(BookLending.Mine())
    }

    func refresh() async {
        if let asking { return await asking.value }
        let task = Task {
            guard let desk, let reader else { return }
            await tellBack()
            guard let found = try? await desk.fileLending(), self.reader == reader else { return }
            take(found)
            keep()
            tidy()
            await tellBack()
        }
        asking = task
        await task.value
        asking = nil
    }

    private func take(_ new: BookLending.Mine) {
        var new = new
        // Given back here a moment ago, with no connection to say so.
        let back = givingBack
        for index in new.loans.indices where back.contains(new.loans[index].id) { new.loans[index].isOpen = false }
        if mine != new { mine = new }
        if loans.loans != new.loans { loans.loans = new.loans }
        let known = Dictionary(uniqueKeysWithValues: computers.map { ($0.id, $0) })
        guard let desk else { return computers = [] }
        let now = new.computers.map { about -> MyComputer in
            guard let computer = known[about.id] else {
                return MyComputer(about, desk: desk, transport: transport) { [weak self] in self?.forget($0) }
            }
            if computer.about != about { computer.about = about }
            return computer
        }
        if now.map(\.id) != computers.map(\.id) { computers = now }
    }

    private func keep() {
        guard let reader, let data = try? JSONEncoder().encode(Kept(reader: reader, mine: mine)) else { return }
        defaults.set(data, forKey: "lending.mine")
    }

    private func forget(_ id: UUID) {
        computers.removeAll { $0.id == id }
        mine.computers.removeAll { $0.id == id }
        keep()
        let desk = desk
        Task { try? await desk?.forget(computer: id) }
    }

    // MARK: - Books that go back

    func loan(_ book: LocalBook) -> BookLending.Loan? { book.loanId.flatMap { id in mine.loans.first { $0.id == id } } }

    /// Why this file stays closed now, if it does.
    func hold(_ book: LocalBook) -> BookLending.Hold? { BookLending.hold(book, mine) }

    /// Takes the books whose time is up off this device. One that is open waits until it is closed.
    func tidy() {
        guard let library, reader != nil else { return }
        for book in library.books where book.isBorrowed && BookLending.hold(book, mine) == .returned && CloudLibrary.shared.openBook != book.id {
            library.remove(book)
        }
        let here = Set(library.books.compactMap(\.loanId))
        // Asked for back, and not on this device (any more): it may be free for somebody else.
        givingBack.formUnion(mine.loans.filter { !$0.isOpen && !here.contains($0.id) }.map(\.id))
        // A computer that was disconnected somewhere else.
        let connected = Set(computers.map(\.key))
        for book in library.books {
            guard let home = book.home, home.kind == .computer, !connected.contains(home) else { continue }
            if book.isAway { library.remove(book) } else { library.update(book.id) { $0.sourceKey = nil } }
        }
    }

    /// Returns a borrowed book: its file goes now, and its owner's copy is free when we could say so.
    func giveBack(_ id: UUID) async {
        givingBack.insert(id)
        if let index = mine.loans.firstIndex(where: { $0.id == id }) { mine.loans[index].isOpen = false }
        loans.loans = mine.loans
        keep()
        tidy()
        await tellBack()
    }

    private func tellBack() async {
        guard let desk, let library else { return }
        for id in givingBack where !library.books.contains(where: { $0.loanId == id }) {
            guard (try? await desk.giveBack(loan: id, phone: phone)) != nil else { return }
            givingBack.remove(id)
        }
    }

    /// Asks again a moment after something was borrowed, shared or returned.
    func changed() async {
        asking?.cancel()
        await asking?.value
        await refresh()
    }
}
