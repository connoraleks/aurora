import Foundation
import Observation
import ReaderKit

/// A borrowed book that is open: its files on its owner's computer, and what the readers read it from.
struct RemoteBook {
    /// Asks for the next ticket when an hour is over, for as long as the book is open.
    let client: ComputerClient
    let files: [RemoteFile]
    /// An ebook's or comic's bytes. Nil for an audiobook, which plays from `files`.
    var source: (any ByteSource)?

    func close() { files.forEach { $0.close() } }
}

/// One copy of a book the club shares, for as long as it is open here. The database counts the
/// copies (`LendingDesk`): it is asked for one when the book opens, told every few seconds that it
/// still is, and says when it has to close, because its owner opened it or somebody else has it.
///
/// The reader's screen and the audiobook player each hold on to it (`claim`), and it is given up
/// when neither does.
@MainActor
@Observable
final class OpenCopy {
    enum Kind: Equatable {
        /// The reader's own. It opens at once and is counted meanwhile, unless every copy is `isOut`.
        case mine(isOut: Bool)
        /// Read straight from a clubmate's computer.
        case borrowed
        /// Here for some days, with its owner's yes. Nobody else has to be asked.
        case offline(until: Date)

        var isMine: Bool { if case .mine = self { true } else { false } }
    }

    enum Phase: Equatable {
        case idle
        /// How far it is, once that's known.
        case opening(Double?)
        case open
        case closed(BookLending.Closed)
    }

    enum Holder: Hashable { case reader, player }

    /// How often it says it is still open, how long an answer may take, and how long none may come
    /// before it closes by itself. The database gives a copy away after a minute without a word.
    struct Pace {
        var beat = Duration.seconds(10)
        var patience = Duration.seconds(15)
        var silence: TimeInterval = 25
    }

    let fileId: UUID
    @ObservationIgnored private(set) var kind: Kind
    /// Whose it is, for the words. Nil for the reader's own.
    @ObservationIgnored private(set) var owner: String?
    private(set) var phase = Phase.idle
    @ObservationIgnored private(set) var remote: RemoteBook?

    @ObservationIgnored private let desk: LendingDesk?
    @ObservationIgnored private let phone: UUID
    @ObservationIgnored private let pace: Pace
    @ObservationIgnored private let load: (BookLending.Ticket?, @escaping @MainActor (Double) -> Void) async throws -> RemoteBook
    /// Who has it open, and what to do for each when it closes by itself.
    @ObservationIgnored private var holders: [Holder: () -> Void] = [:]
    @ObservationIgnored private var running: Task<Void, Never>?
    /// Giving the copy up, which the next opening waits for.
    @ObservationIgnored private var leaving: Task<Void, Never>?

    init(_ fileId: UUID, _ kind: Kind, owner: String?, desk: LendingDesk?, phone: UUID, pace: Pace,
         load: @escaping (BookLending.Ticket?, @escaping @MainActor (Double) -> Void) async throws -> RemoteBook) {
        self.fileId = fileId
        self.kind = kind
        self.owner = owner
        self.desk = desk
        self.phone = phone
        self.pace = pace
        self.load = load
    }

    var isHeld: Bool { !holders.isEmpty }

    /// How the book stands now. One that is open stays what it was until it is closed.
    func update(_ kind: Kind, owner: String?) {
        guard !isHeld else { return }
        self.kind = kind
        self.owner = owner
    }

    /// Why it isn't open, in words.
    var closedWords: String? {
        if case .closed(let why) = phase { BookLending.closedText(why, owner: owner) } else { nil }
    }

    /// Not to be shown yet: a clubmate's until it is open, or the reader's own when its copies are out.
    var isWaiting: Bool {
        switch phase {
        case .idle, .opening: kind != .mine(isOut: false)
        case .open, .closed: false
        }
    }

    /// Opens it, or joins whoever has it open here already.
    func claim(_ holder: Holder, onClose: @escaping () -> Void = {}) {
        holders[holder] = onClose
        guard running == nil else { return }
        phase = kind == .mine(isOut: false) ? .open : .opening(nil)
        running = Task { await run() }
    }

    func release(_ holder: Holder) {
        guard holders.removeValue(forKey: holder) != nil, holders.isEmpty else { return }
        phase = .idle
        end()
        leave()
    }

    /// Waits until it is open. False when it closed instead.
    func isReady() async -> Bool {
        while isWaiting, isHeld {
            await withCheckedContinuation { done in
                withObservationTracking { _ = phase } onChange: { Task { done.resume() } }
            }
        }
        return phase == .open
    }

    private func end() {
        running?.cancel()
        running = nil
        remote?.close()
        remote = nil
    }

    private func close(_ why: BookLending.Closed) {
        guard isHeld else { return }
        end()
        phase = .closed(why)
        let told = holders.values
        holders = [:]
        told.forEach { $0() }
    }

    private func leave() {
        if case .offline = kind { return }
        leaving = Task { [desk, fileId, phone, leaving] in
            await leaving?.value
            // Untold, it is free after a minute anyway.
            try? await desk?.closeFile(fileId, phone: phone)
        }
    }

    // MARK: - While it is open

    private func run() async {
        if case .offline(let until) = kind {
            phase = .open
            try? await Task.sleep(for: .seconds(max(0, until.timeIntervalSinceNow)))
            if !Task.isCancelled { close(.daysOver) }
            return
        }
        await leaving?.value
        do {
            guard let desk else { throw ComputerProblem.notAnswering(.loan) }
            let answer = try await inTime { [fileId, phone] in try await desk.openFile(fileId, phone: phone) }
            guard !Task.isCancelled else { return }
            guard answer.isOpen else { return refused(answer) }
            if kind == .borrowed {
                // It counts as open from here on, also while a big one is on its way.
                async let kept: Void = keep()
                try await fetch(answer.wayIn)
                await kept
            } else {
                phase = .open
                await keep()
            }
        } catch {
            guard !Task.isCancelled else { return }
            switch kind {
            case .mine(isOut: false): await keep()
            case .mine: close(.trouble("Your copies are out, and Book Worms can't be reached to see if one is back. Check your connection and try again."))
            default:
                close(.trouble(ErrorText.reason(error)))
                leave()
            }
        }
    }

    private func refused(_ answer: BookLending.Answer) {
        let why = answer.why ?? .notShared
        // The reader stopped sharing their own book, on the website say: nobody counts it any more.
        if kind.isMine, why == .notShared { return phase = .open }
        close(.why(why, answer.readers ?? []))
    }

    private func fetch(_ ticket: BookLending.Ticket?) async throws {
        let found = try await load(ticket) { [weak self] part in
            if case .opening = self?.phase { self?.phase = .opening(part) }
        }
        guard !Task.isCancelled else { return found.close() }
        remote = found
        phase = .open
    }

    /// Says every few seconds that it is open, until it closes.
    private func keep() async {
        var silentSince: Date?
        while true {
            try? await Task.sleep(for: pace.beat)
            guard !Task.isCancelled, let desk else { return }
            do {
                let answer = try await inTime { [fileId, phone] in try await desk.keepOpen(fileId, phone: phone) }
                guard !Task.isCancelled else { return }
                silentSince = nil
                if !answer.isOpen { return refused(answer) }
            } catch {
                guard !Task.isCancelled else { return }
                // From the first answer that didn't come: a phone that slept missed none.
                let since = silentSince ?? Date()
                silentSince = since
                // The reader's own stays open: it is theirs, and it is here.
                if kind == .borrowed, Date().timeIntervalSince(since) >= pace.silence {
                    close(.lost)
                    return leave()
                }
            }
        }
    }

    private func inTime(_ ask: @escaping @MainActor () async throws -> BookLending.Answer) async throws -> BookLending.Answer {
        let asking = Task { try await ask() }
        let limit = Task { [patience = pace.patience] in
            try await Task.sleep(for: patience)
            asking.cancel()
        }
        defer { limit.cancel() }
        return try await withTaskCancellationHandler { try await asking.value } onCancel: { asking.cancel() }
    }
}
