import Foundation
import Supabase

/// Messages: a club's chat and private messages between friends. Mirrors
/// src/app/(app)/messages/actions.ts; the database decides who may read and write what.
extension AuroraAPI {
    /// Your conversations, newest first. For more, pass the last one's `at`; `search` matches a
    /// club's or a friend's name.
    func conversations(before: String? = nil, search: String = "", limit: Int = Chat.conversationPage) async throws -> [Conversation] {
        struct Params: Encodable {
            let p_before: String?
            let p_limit: Int
            let p_search: String?
        }
        let words = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await client
            .rpc("my_conversations", params: Params(p_before: before, p_limit: limit, p_search: words.isEmpty ? nil : words))
            .execute()
            .value
    }

    /// One conversation, with the books its book button offers; nil when it isn't open to you.
    func conversation(_ id: UUID) async throws -> Conversation? {
        struct Params: Encodable { let p_conversation: UUID }
        return try await client.rpc("conversation", params: Params(p_conversation: id)).execute().value
    }

    /// A club's chat as its row on the club's page shows it: nil when it is switched off, when
    /// you aren't a member, or on any error, so the club's page never fails over it.
    func clubChat(_ clubId: UUID) async -> Conversation? {
        struct Params: Encodable { let p_club: UUID }
        let chat: Conversation?? = try? await client.rpc("club_chat", params: Params(p_club: clubId)).execute().value
        return chat ?? nil
    }

    /// A page of a conversation: the newest one, or the one before `start`.
    func messages(in conversation: UUID, before start: MessagePage.Start? = nil) async throws -> MessagePage {
        struct Params: Encodable {
            let p_conversation: UUID
            let p_before: String?
            let p_before_id: UUID?
            let p_limit: Int
        }
        return try await client
            .rpc("chat_messages", params: Params(p_conversation: conversation, p_before: start?.before, p_before_id: start?.beforeId, p_limit: Chat.page))
            .execute()
            .value
    }

    /// The conversation with a friend, started when there is none. Nil when you aren't friends.
    func openConversation(username: String) async throws -> UUID? {
        struct Row: Decodable { let id: UUID }
        struct Params: Encodable { let p_friend: UUID }
        let rows: [Row] = try await client.from("profiles").select("id").eq("username", value: username).limit(1).execute().value
        guard let friend = rows.first?.id else { return nil }
        do {
            return try await client.rpc("open_conversation", params: Params(p_friend: friend)).execute().value
        } catch let error as PostgrestError where error.code == "42501" {
            return nil
        }
    }

    /// Sends a message. `clientId` is this app's own id for it: sending the same one again never
    /// makes a second message.
    func sendMessage(_ body: String, to conversation: UUID, clientId: UUID, replyTo: UUID?, about book: UUID?) async throws {
        struct Params: Encodable {
            let p_conversation: UUID
            let p_body: String
            let p_client_id: UUID
            let p_reply_to: UUID?
            /// The database adds how far you are in it.
            let p_book: UUID?
        }
        try await client
            .rpc("send_message", params: Params(p_conversation: conversation, p_body: body, p_client_id: clientId, p_reply_to: replyTo, p_book: book))
            .execute()
    }

    func editMessage(_ id: UUID, body: String) async throws {
        struct Params: Encodable {
            let p_message: UUID
            let p_body: String
        }
        try await client.rpc("edit_message", params: Params(p_message: id, p_body: body)).execute()
    }

    func deleteMessage(_ id: UUID) async throws {
        try await client.rpc("delete_message", params: MessageParams(p_message: id)).execute()
    }

    /// Marks a message as a spoiler for a book: everyone who hasn't got as far as you gets the cover.
    func coverMessage(_ id: UUID, book: UUID) async throws {
        struct Params: Encodable {
            let p_message: UUID
            let p_book: UUID
        }
        try await client.rpc("cover_message", params: Params(p_message: id, p_book: book)).execute()
    }

    func uncoverMessage(_ id: UUID) async throws {
        try await client.rpc("uncover_message", params: MessageParams(p_message: id)).execute()
    }

    /// "Show anyway" on a covered message, for you alone.
    func revealMessage(_ id: UUID) async throws {
        try await client.rpc("reveal_message", params: MessageParams(p_message: id)).execute()
    }

    func reactToMessage(_ id: UUID, kind: String, on: Bool) async throws {
        struct Params: Encodable {
            let p_message: UUID
            let p_kind: String
            let p_on: Bool
        }
        try await client.rpc("react_to_message", params: Params(p_message: id, p_kind: kind, p_on: on)).execute()
    }

    /// Takes a message down for the whole club, or puts it back. For the club's admins.
    func hideMessage(_ id: UUID, hidden: Bool) async throws {
        struct Params: Encodable {
            let p_message: UUID
            let p_hidden: Bool
        }
        try await client.rpc("hide_message", params: Params(p_message: id, p_hidden: hidden)).execute()
    }

    /// Marks everything in a conversation as read.
    func readConversation(_ id: UUID) async throws {
        struct Params: Encodable { let p_conversation: UUID }
        try await client.rpc("read_conversation", params: Params(p_conversation: id)).execute()
    }

    func muteConversation(_ id: UUID, muted: Bool) async throws {
        struct Params: Encodable {
            let p_conversation: UUID
            let p_muted: Bool
        }
        try await client.rpc("mute_conversation", params: Params(p_conversation: id, p_muted: muted)).execute()
    }

    private struct MessageParams: Encodable { let p_message: UUID }
}

/// Tells an open Messages page that something is new. The signal only says which conversation:
/// what was said is asked for afterwards, where the database checks who may read it.
///
/// One connection serves every page that listens. It opens with the first and closes shortly
/// after the last one leaves, so stepping from the list into a chat keeps it.
@MainActor
final class ChatInbox {
    static let shared = ChatInbox()

    private var listeners: [UUID: AsyncStream<UUID?>.Continuation] = [:]
    private var connection: Task<Void, Never>?
    private var closing: Task<Void, Never>?

    /// A conversation's id when something is new in it. Nil when anything might be: the signal
    /// just connected, or it can't, and this is the regular check in its place.
    func news(_ api: AuroraAPI) -> AsyncStream<UUID?> {
        let (stream, continuation) = AsyncStream.makeStream(of: UUID?.self, bufferingPolicy: .bufferingNewest(20))
        let id = UUID()
        listeners[id] = continuation
        continuation.onTermination = { _ in
            Task { @MainActor in ChatInbox.shared.leave(id) }
        }
        closing?.cancel()
        closing = nil
        if connection == nil { connection = Task { await self.listen(api) } }
        return stream
    }

    private func leave(_ id: UUID) {
        listeners[id] = nil
        guard listeners.isEmpty, closing == nil else { return }
        closing = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            connection?.cancel()
            connection = nil
            closing = nil
        }
    }

    private func tell(_ conversation: UUID?) {
        for listener in listeners.values { listener.yield(conversation) }
    }

    /// Stays connected until cancelled, trying again on every regular check while it isn't.
    private func listen(_ api: AuroraAPI) async {
        while !Task.isCancelled {
            guard let me = try? await api.currentUserId() else {
                try? await Task.sleep(for: Chat.poll)
                continue
            }
            // A channel that was removed can't be joined again, so every try makes its own.
            let channel = api.client.channel("inbox:\(me.uuidString.lowercased())") { $0.isPrivate = true }
            // Asked for before joining, or the first signals would be missed.
            let signals = channel.broadcastStream(event: "chat")
            let states = channel.statusChange
            let hearing = Task {
                for await signal in signals { tell(Self.conversation(in: signal)) }
            }
            let joining = Task {
                for await state in states where state == .subscribed { tell(nil) }
            }
            await api.client.realtimeV2.setAuth()
            try? await channel.subscribeWithError()
            while !Task.isCancelled {
                try? await Task.sleep(for: Chat.poll)
                guard !Task.isCancelled else { break }
                if channel.status != .subscribed {
                    tell(nil)
                    break
                }
            }
            hearing.cancel()
            joining.cancel()
            await api.client.removeChannel(channel)
        }
    }

    /// The signal's own words sit under "payload" in what the channel hands over.
    nonisolated static func conversation(in signal: JSONObject) -> UUID? {
        let words = signal["payload"]?.objectValue ?? signal
        return words["conversation"]?.stringValue.flatMap(UUID.init(uuidString:))
    }
}
