import Foundation
import Observation
import Supabase

/// An open chat: what it holds, what is on its way out, and what you can do in it.
@MainActor @Observable final class ChatModel {
    enum Phase: Equatable {
        case loading, open, failed
        /// Not open to you, or not anymore: you left the club, or one of you blocked the other.
        case gone
        /// Opened by a friend's name, but the two of you aren't friends: their page instead.
        case person(String)
    }

    /// A message on its way: shown at the foot of the chat until the real one is there.
    struct Outgoing: Identifiable, Hashable {
        /// Kept when it's sent again, so it can never arrive twice.
        let id: UUID
        let body: String
        let reply: UUID?
        let book: UUID?
        var problem: String?
    }

    enum Item: Identifiable, Hashable {
        case row(Chat.Row)
        case outgoing(Outgoing)

        var id: String {
            switch self {
            case .row(let row): row.id
            case .outgoing(let message): message.id.uuidString
            }
        }
    }

    enum Part { case messages, all }

    private(set) var phase = Phase.loading
    /// Why the chat couldn't be opened.
    private(set) var openProblem = ""
    private(set) var conversation: Conversation?
    private(set) var items: [Item] = []
    /// The books shared here by a link, for their cards.
    private(set) var shared: [UUID: BookSummary] = [:]
    /// There are earlier messages than the ones on screen.
    private(set) var hasOlder = false
    private(set) var loadingOlder = false
    /// Loading them just failed: the button is there for another try, nothing asks by itself.
    private(set) var olderFailed = false
    /// The newest message there is, to know when there is something to mark as read.
    private(set) var newest: UUID?
    private(set) var me: UUID?
    private(set) var filter = true
    /// Why something you did here didn't work.
    var problem: String?

    private let api: AuroraAPI
    private let route: ChatRoute
    private var id: UUID?
    private var chat = Chat.Loaded()
    private var waiting: [Outgoing] = []
    /// Links to a book you can't open: nothing to ask for again.
    private var closedBooks: Set<UUID> = []
    /// One request at a time: news that comes in while one runs asks for one more after it.
    private var running = false
    private var again: Part?
    /// Messages go out in the order they were written, even when the first is slow.
    private var line: Task<Void, Never>?

    init(api: AuroraAPI, route: ChatRoute) {
        self.api = api
        self.route = route
    }

    var name: String { conversation?.name ?? "" }
    var isClub: Bool { conversation?.isClub ?? false }
    var isAdmin: Bool { conversation?.club?.role.isAdmin ?? false }
    var canWrite: Bool { conversation?.writing == .yes }
    var books: [ChatPlace] { conversation?.books ?? [] }

    func isMine(_ message: ChatMessage) -> Bool { message.author != nil && message.author?.id == me }

    // MARK: Reading

    /// Loads the chat the first time; after that it's current already, or the news says so.
    func open() async {
        guard phase != .open else { return }
        phase = .loading
        do {
            if me == nil { me = try await api.currentUserId() }
            if id == nil {
                switch route {
                case .conversation(let conversation):
                    id = conversation
                case .friend(let username):
                    id = try await api.openConversation(username: username)
                    if id == nil {
                        phase = .person(username)
                        return
                    }
                }
            }
        } catch {
            openProblem = ErrorText.reason(error, unknown: "Try again in a moment.")
            phase = .failed
            return
        }
        if let profile = try? await api.editableProfile() { filter = profile.filterProfanity }
        await refresh(.all)
        if phase == .loading { phase = .failed }
    }

    /// Something is new: here, or anywhere when there's no conversation with the news.
    func heard(_ conversation: UUID?) async {
        if conversation == nil { await refresh(.all) } else if conversation == id { await refresh(.messages) }
    }

    /// In a task of its own: the page's task is canceled when the page goes off screen, and a
    /// message you just sent must still arrive.
    func refresh(_ part: Part) async {
        guard let id else { return }
        if running {
            again = again == .all ? .all : part
            return
        }
        running = true
        await Task {
            var next: Part? = part
            while let part = next {
                await fetch(id, part)
                next = phase == .gone ? nil : again
                again = nil
            }
            running = false
        }.value
    }

    private func fetch(_ id: UUID, _ part: Part) async {
        async let header = part == .all ? self.header(id) : nil
        let page = await result { try await self.api.messages(in: id) }
        let opened = await header
        if case .success(nil) = opened { return close() }
        if case .failure(let error) = page, code(of: error) == "42501" { return close() }
        if phase != .open {
            if case .failure(let error) = page { openProblem = ErrorText.reason(error, unknown: "Try again in a moment.") }
            if case .failure(let error) = opened { openProblem = ErrorText.reason(error, unknown: "Try again in a moment.") }
        }
        if case .success(let found?) = opened { conversation = found }
        if case .success(let latest) = page {
            await loadBooks(sharedIn: latest.messages)
            chat.merge(latest: latest)
            if conversation != nil { phase = .open }
        }
        arrange()
    }

    /// The books these messages share, before the messages show, so a card doesn't push the chat
    /// about as it comes in. When they can't be had, the link stays a link.
    private func loadBooks(sharedIn messages: [ChatMessage]) async {
        let ids = Set(messages.compactMap { $0.body.flatMap(Chat.sharedBook)?.id }).subtracting(shared.keys).subtracting(closedBooks)
        guard !ids.isEmpty, let found = try? await api.books(Array(ids)) else { return }
        for book in found { shared[book.id] = book }
        closedBooks.formUnion(ids.subtracting(found.map(\.id)))
    }

    private func header(_ id: UUID) async -> Result<Conversation?, Error>? {
        await result { try await self.api.conversation(id) }
    }

    private func close() {
        conversation = nil
        phase = .gone
    }

    /// In a task of its own, like `refresh`: the page's task that asks for them ends as soon as
    /// `loadingOlder` changes, which canceled every request it had just started.
    func loadOlder() async {
        guard let id, let start = chat.next, !loadingOlder else { return }
        loadingOlder = true
        await Task {
            do {
                let page = try await api.messages(in: id, before: start)
                await loadBooks(sharedIn: page.messages)
                // The news may have started the chat over meanwhile.
                if chat.next == start { chat.merge(older: page) }
                olderFailed = false
            } catch {
                olderFailed = true
                problem = "Couldn't load earlier messages. " + ErrorText.reason(error, unknown: "Try again.")
            }
            loadingOlder = false
            arrange()
        }.value
    }

    /// What's on screen has been seen.
    func markRead() async {
        guard let id, newest != nil else { return }
        try? await api.readConversation(id)
    }

    /// Puts what's loaded and what's on its way into rows. Done when either changes and not while
    /// drawing: a long chat has hundreds of dates to read.
    private func arrange() {
        let arrived = Set(chat.messages.compactMap(\.clientId))
        waiting.removeAll { arrived.contains($0.id) }
        items = Chat.rows(chat.messages).map(Item.row) + waiting.map(Item.outgoing)
        hasOlder = chat.next != nil
        newest = chat.messages.last?.id
    }

    /// The row a message is in, when it's loaded.
    func row(of message: UUID) -> String? {
        chat.messages.first { $0.id == message }.map { ($0.clientId ?? $0.id).uuidString }
    }

    // MARK: Writing

    func send(_ body: String, reply: ChatMessage?, book: UUID?) {
        let message = Outgoing(id: UUID(), body: body, reply: reply?.id, book: book)
        waiting.append(message)
        arrange()
        deliver(message)
    }

    func retry(_ message: Outgoing) {
        set(nil, on: message.id)
        deliver(message)
    }

    func discard(_ message: Outgoing) {
        waiting.removeAll { $0.id == message.id }
        arrange()
    }

    private func deliver(_ message: Outgoing) {
        guard let id else { return }
        line = Task { [line] in
            await line?.value
            do {
                try await api.sendMessage(message.body, to: id, clientId: message.id, replyTo: message.reply, about: message.book)
                await refresh(.messages)
            } catch {
                let code = code(of: error)
                set(Chat.sendProblem(error, code: code), on: message.id)
                // Not allowed anymore: show why in the writing box's place.
                if code == "42501" { await refresh(.all) }
            }
        }
    }

    private func set(_ problem: String?, on message: UUID) {
        guard let i = waiting.firstIndex(where: { $0.id == message }) else { return }
        waiting[i].problem = problem
        arrange()
    }

    // MARK: Changing

    func react(_ message: ChatMessage, kind: String, on: Bool) async {
        if let i = chat.messages.firstIndex(where: { $0.id == message.id }) {
            chat.messages[i].reactions = Chat.toggled(chat.messages[i].reactions, kind: kind, on: on)
            Motion.run { arrange() }
        }
        await change("Couldn't save your reaction.") { try await self.api.reactToMessage(message.id, kind: kind, on: on) }
    }

    func cover(_ message: ChatMessage, book: UUID) async {
        await change("Couldn't cover that message.") { try await self.api.coverMessage(message.id, book: book) }
    }

    func uncover(_ message: ChatMessage) async {
        await change("Couldn't uncover that message.") { try await self.api.uncoverMessage(message.id) }
    }

    func reveal(_ message: ChatMessage) async {
        await change("Couldn't show that message.") { try await self.api.revealMessage(message.id) }
    }

    func hide(_ message: ChatMessage, hidden: Bool) async {
        await change("Couldn't change that.") { try await self.api.hideMessage(message.id, hidden: hidden) }
    }

    func delete(_ message: ChatMessage) async {
        await change("Couldn't delete that message.") { try await self.api.deleteMessage(message.id) }
    }

    /// Throws when it couldn't be saved, for the form to say so.
    func edit(_ message: ChatMessage, body: String) async throws {
        try await api.editMessage(message.id, body: body)
        await refresh(.messages)
    }

    func setMuted(_ muted: Bool) async {
        guard let id else { return }
        do {
            try await api.muteConversation(id, muted: muted)
            conversation?.muted = muted
        } catch {
            problem = "Couldn't change that. " + ErrorText.reason(error, unknown: "Try again.")
        }
    }

    /// Blocks the friend this chat is with. True once it's done.
    func block() async -> Bool {
        guard let friend = conversation?.friend else { return false }
        do {
            try await api.block(friend.id)
            return true
        } catch {
            problem = "Couldn't change that. " + ErrorText.reason(error, unknown: "Try again.")
            return false
        }
    }

    /// Changes a message, then shows it as the database has it.
    private func change(_ otherwise: String, _ work: @escaping () async throws -> Void) async {
        if case .failure(let error) = await result(work) { problem = "\(otherwise) " + ErrorText.reason(error, unknown: "Try again.") }
        await refresh(.messages)
    }

    private func result<Value>(_ work: () async throws -> Value) async -> Result<Value, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    private func code(of error: Error) -> String? { (error as? PostgrestError)?.code }
}
