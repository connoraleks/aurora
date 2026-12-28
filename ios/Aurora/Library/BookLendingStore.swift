import Foundation
import Observation

/// The clubmates' books the reader took offline, as a place: each comes from its owner's iCloud
/// and its file leaves this device when its days are over. The ones that are only open are read
/// from there and never come here (`OpenCopy`).
@MainActor
final class LoanPlace: FetchingPlace {
    fileprivate var goIn: ((UUID) async throws -> SharedCopy)?

    let key = PlaceKey.loans
    let name = "Borrowed books"
    let reach = PlaceReach.ready
    /// The library has a row for each, and that is enough to fetch one.
    let books: [PlaceBook] = []

    func refresh() async {}

    func fetch(_ book: PlaceBook, into folder: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> FetchedBook {
        guard let id = UUID(uuidString: book.inside), let goIn else { throw CloudProblem.letGo }
        let copy = try await goIn(id)
        let parts = try copy.files.enumerated().map { number, file -> PlaceFiles.Part in
            let name: String
            if book.format == .audiobook {
                guard AudioFiles.extensions.contains(file.ext) else { throw CloudProblem.cannotOpen }
                name = String(format: "%04d.%@", number + 1, file.ext)
            } else {
                guard ["epub", "pdf", "cbz", "cbr"].contains(file.ext) else { throw CloudProblem.cannotOpen }
                name = CloudShelf.fileName(for: LocalBook(away: book), ext: file.ext)
            }
            let target = folder.appendingPathComponent(name)
            return PlaceFiles.Part(file: target, size: file.size) { try await copy.save(number, to: target, progress: $0) }
        }
        try await PlaceFiles.gather(parts, progress: progress)
        return FetchedBook(files: parts.map(\.file))
    }

    func disconnect() {}
}

/// What the reader lends and borrows: their books in their own iCloud, who has them, and the ones
/// they have from others. The database decides; this keeps to it, and to the last thing it said when
/// there is no connection.
@MainActor
@Observable
final class BookLendingStore {
    private(set) var mine = BookLending.Mine()
    /// The reader's books that clubs may open. Asked for by Settings.
    private(set) var shared: [BookLending.SharedBook] = []
    /// Books on their way to the reader's iCloud for a club, in the order they were shared.
    private(set) var sharing: [BookLending.Sharing] = []
    /// How far each is.
    private(set) var sent: [UUID: Double] = [:]
    /// Why one doesn't get on, in words, until the next try.
    private(set) var stuck: [UUID: String] = [:]
    let loans = LoanPlace()

    @ObservationIgnored private var desk: LendingDesk?
    @ObservationIgnored private var reader: UUID?
    @ObservationIgnored private weak var library: LibraryStore?
    @ObservationIgnored private let cloud: BookCloud
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// The one book that is going to iCloud now.
    @ObservationIgnored private var sending: (id: UUID, task: Task<Void, Never>)?
    /// Copies nobody can open any more, to be taken out of iCloud.
    @ObservationIgnored private var ended: Set<UUID> = []
    @ObservationIgnored private var hasLooked = false
    /// Gets one of the reader's books here, if its file is somewhere else (`BookPlaces`).
    @ObservationIgnored var bring: ((UUID) async throws -> LocalBook)?
    @ObservationIgnored private let pace: OpenCopy.Pace
    /// The books that are open, or were, by `LocalBook.id`: which member's copy a book opens as can change.
    @ObservationIgnored private var copies: [UUID: OpenCopy] = [:]
    /// Books taken offline that are gone from this device, for the database to hear about.
    private var givingBack: Set<UUID> {
        get { Set((backKey.flatMap(defaults.stringArray) ?? []).compactMap { UUID(uuidString: $0) }) }
        set { if let backKey { defaults.set(newValue.map(\.uuidString).sorted(), forKey: backKey) } }
    }
    private var backKey: String? { reader.map { "lending.back.\($0.uuidString)" } }

    init(cloud: BookCloud = CloudShares.shared, defaults: UserDefaults = .standard, pace: OpenCopy.Pace = .init()) {
        self.cloud = cloud
        self.pace = pace
        self.defaults = defaults
        // Its days run already: the database gives the way in again.
        loans.goIn = { [weak self] file in
            guard let self, let desk = self.desk else { throw CloudProblem.notAnswering }
            let answer = try await desk.openFile(file, phone: self.phone)
            guard answer.isOpen, let address = answer.address else { throw CloudProblem.letGo }
            return try await self.cloud.join(address)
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
        sharing = sharingKey.flatMap(defaults.data).flatMap { try? JSONDecoder().decode([BookLending.Sharing].self, from: $0) } ?? []
        tidy()
    }

    /// Signed out: what is borrowed belongs to the account, and stays closed until it is back.
    func disconnect() {
        asking?.cancel()
        sending?.task.cancel()
        sending = nil
        (shared, sharing, sent, stuck) = ([], [], [:], [:])
        (ended, hasLooked) = ([], false)
        for copy in copies.values where copy.isHeld { copy.release(.reader); copy.release(.player) }
        copies = [:]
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
            ended.formUnion(Set(mine.lent.map(\.cloudKey)).subtracting(found.lent.map(\.cloudKey)))
            take(found)
            keep()
            tidy()
            await tellBack()
            goOnSharing()
            Task { await clearCloud() }
        }
        asking = task
        await task.value
        asking = nil
    }

    private func take(_ new: BookLending.Mine) {
        var new = new
        // Given back here a moment ago, with no connection to say so.
        let back = givingBack
        new.offline.removeAll { back.contains($0.fileId) && $0.phone == phone }
        if mine != new { mine = new }
    }

    private func keep() {
        guard let reader, let data = try? JSONEncoder().encode(Kept(reader: reader, mine: mine)) else { return }
        defaults.set(data, forKey: "lending.mine")
    }

    // MARK: - Open books

    /// The copy a book needs while it is open. Nil for one nobody else has a part in.
    func copy(for book: LocalBook) -> OpenCopy? {
        let kind: OpenCopy.Kind, file: UUID
        if let borrowed = book.borrowedFile {
            file = borrowed
            kind = book.isAway ? .borrowed : offline(book).map { .offline(until: $0.end) } ?? .borrowed
        } else if let lent = BookLending.lent(book, mine), desk != nil {
            file = lent.fileId
            kind = .mine(isOut: BookLending.isOut(lent))
        } else {
            return nil
        }
        let owner = kind.isMine ? nil : book.lentBy
        if let known = copies[book.id] {
            known.update(file, kind, owner: owner)
            return known
        }
        let copy = OpenCopy(file, kind, owner: owner, desk: desk, phone: phone, pace: pace) { [cloud, weak library] address, file, owner, progress in
            library?.update(book.id) { $0.borrows(file, from: owner) }
            return try await BorrowedBook.load(book.id, from: try await cloud.join(address), library: library, progress: progress)
        }
        copies[book.id] = copy
        return copy
    }

    /// Where a borrowed book that is open is read from. Nil for a book that is here.
    func remote(_ book: LocalBook) -> RemoteBook? { copies[book.id]?.remote }

    func isOpen(_ book: LocalBook) -> Bool { copies[book.id]?.isHeld == true }

    // MARK: - Books taken offline

    /// The days this device has with a clubmate's book, if it has any.
    func offline(_ book: LocalBook) -> BookLending.Offline? { BookLending.offline(book, mine, phone: phone) }
    func offline(_ file: UUID) -> BookLending.Offline? { mine.offline.first { $0.fileId == file && $0.phone == phone && $0.keep && $0.end > Date() } }

    /// With its owner's yes: its days start now, and the file may come here.
    func takeOffline(_ file: UUID) async throws {
        guard let desk else { throw CloudProblem.notAnswering }
        let answer = try await desk.takeOffline(file, phone: phone)
        guard answer.isOpen else { throw SocialError.message(BookLending.closedText(.why(answer.why ?? .notShared, answer.readers ?? []), owner: nil)) }
        await changed()
    }

    /// Takes the files whose days are over off this device. The book stays listed, with its place
    /// and notes. One that is open waits until it is closed.
    func tidy() {
        guard let library, reader != nil else { return }
        for book in library.books where !book.isAway && offline(book) == nil {
            guard book.isBorrowed, !isOpen(book) else { continue }
            library.letGoOfFile(book.id)
        }
        let here = Set(library.books.filter { !$0.isAway }.compactMap(\.borrowedFile))
        // Asked for back, and not on this device (any more): it may be free for somebody else.
        givingBack.formUnion(mine.offline.filter { !$0.keep && $0.phone == phone && !here.contains($0.fileId) }.map(\.fileId))
    }

    /// Gives a book back before its days are over: its file goes now, and its owner's copy is free
    /// once we could say so.
    func giveBack(_ file: UUID) async {
        guard mine.offline.contains(where: { $0.fileId == file && $0.phone == phone }) else { return }
        givingBack.insert(file)
        mine.offline.removeAll { $0.fileId == file && $0.phone == phone }
        keep()
        tidy()
        await tellBack()
    }

    private func tellBack() async {
        guard let desk, let library else { return }
        for file in givingBack where !library.books.contains(where: { $0.borrowedFile == file && !$0.isAway }) {
            guard (try? await desk.giveBack(file, phone: phone)) != nil else { return }
            givingBack.remove(file)
        }
    }

    /// Asks again a moment after something was shared, answered or returned.
    func changed() async {
        asking?.cancel()
        await asking?.value
        await refresh()
    }

    // MARK: - Sharing a book

    private var sharingKey: String? { reader.map { "lending.sharing.\($0.uuidString)" } }
    private var hasSharedKey: String? { reader.map { "lending.shared.\($0.uuidString)" } }

    private func keepSharing() {
        guard let sharingKey else { return }
        if sharing.isEmpty { defaults.removeObject(forKey: sharingKey) } else { defaults.set(try? JSONEncoder().encode(sharing), forKey: sharingKey) }
    }

    /// Puts one of the reader's books in their iCloud, and then lends it to a club. It goes on
    /// while the app is open, and from where it was when the app is opened again.
    func share(_ book: LocalBook, as bookId: UUID, with club: UUID) {
        guard let hasSharedKey else { return }
        defaults.set(true, forKey: hasSharedKey)
        let format = book.format
        // One copy in iCloud does for every club.
        let key = mine.lent.first { $0.bookId == bookId && $0.format == format }?.cloudKey ?? sharing.first { $0.bookId == bookId && $0.format == format }?.key
        let new = BookLending.Sharing(id: UUID(), key: key ?? UUID(), file: book.id, title: book.title, clubId: club, bookId: bookId, format: format)
        if let old = sharing.first(where: { $0.bookId == bookId && $0.format == format && $0.clubId == club }) { drop(old) }
        sharing.append(new)
        keepSharing()
        goOnSharing(again: true)
    }

    /// - Parameter again: also those that got stuck.
    func goOnSharing(again: Bool = false) {
        if again { stuck = [:] }
        guard sending == nil, desk != nil, let next = sharing.first(where: { stuck[$0.id] == nil }) else { return }
        sending = (next.id, Task { [weak self] in
            await self?.send(next)
            guard let self, !Task.isCancelled else { return }
            self.sending = nil
            self.goOnSharing()
        })
    }

    private func send(_ item: BookLending.Sharing) async {
        guard let reader, let desk, let library else { return }
        guard let file = library.book(id: item.file), let bring else { return drop(item) }
        do {
            let book = file.isAway ? try await bring(file.id) : file
            let told: @Sendable (Double) -> Void = { part in
                Task { @MainActor [weak self] in if self?.sending?.id == item.id { self?.sent[item.id] = part } }
            }
            let address = try await cloud.put(library.files(of: book), as: item.key, by: reader, progress: told)
            try Task.checkCancellation()
            try await desk.shareFile(item, at: address)
            guard self.reader == reader else { return }
            drop(item)
            await changed()
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            let words = ErrorText.reason(error)
            for other in (error as? CloudProblem)?.stopsAll == true ? sharing : [item] { stuck[other.id] = words }
            sent[item.id] = nil
        }
    }

    private func drop(_ item: BookLending.Sharing) {
        sharing.removeAll { $0.id == item.id }
        sent[item.id] = nil
        stuck[item.id] = nil
        keepSharing()
    }

    func loadShared() async {
        guard let desk, let reader, let found = try? await desk.sharedBooks(), self.reader == reader else { return }
        shared = found
    }

    /// Takes a book back from every club. Its copy leaves the reader's iCloud with it.
    func stopSharing(_ book: BookLending.SharedBook) async throws {
        guard let desk else { throw CloudProblem.notAnswering }
        try await desk.stopSharing(file: book.id, clubId: nil)
        shared.removeAll { $0.id == book.id }
        await changed()
    }

    /// The reader changed their mind before it was there.
    func stopSharing(_ item: BookLending.Sharing) {
        if sending?.id == item.id {
            sending?.task.cancel()
            sending = nil
        }
        drop(item)
        ended.insert(item.key)
        goOnSharing()
        Task { await clearCloud(looking: false) }
    }

    /// Takes the copies nobody can open any more out of the reader's iCloud. Looked for once each
    /// time the app is opened: a book can be taken back on the website, too.
    private func clearCloud(looking: Bool = true) async {
        guard let reader, let hasSharedKey, !mine.lent.isEmpty || defaults.bool(forKey: hasSharedKey) else { return }
        var old = ended
        if looking, !hasLooked, let kept = try? await cloud.kept(by: reader) {
            hasLooked = true
            // A new one may be on its way from another of their devices.
            old.formUnion(kept.filter { $0.value < Date(timeIntervalSinceNow: -86_400) }.keys)
        }
        guard self.reader == reader else { return }
        for key in old.subtracting(mine.lent.map(\.cloudKey)).subtracting(sharing.map(\.key)) {
            if (try? await cloud.remove(key, by: reader)) != nil { ended.remove(key) }
        }
        ended.subtract(mine.lent.map(\.cloudKey))
    }

    /// The account is gone: nothing of it stays behind in iCloud, if that answers.
    func leaveCloud() {
        guard let reader, let hasSharedKey, !mine.lent.isEmpty || defaults.bool(forKey: hasSharedKey) else { return }
        for item in sharing { drop(item) }
        sending?.task.cancel()
        Task { [cloud] in
            for key in ((try? await cloud.kept(by: reader)) ?? [:]).keys { try? await cloud.remove(key, by: reader) }
        }
    }
}
