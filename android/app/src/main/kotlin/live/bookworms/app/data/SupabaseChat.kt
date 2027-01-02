package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.shareIn
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import live.bookworms.rules.Chat
import live.bookworms.rules.ChatBook
import live.bookworms.rules.ChatFrom
import live.bookworms.rules.ChatPage
import live.bookworms.rules.Conversation
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason

/** Messages at the database: the same questions and changes as the iPhone app's (ChatAPI.swift). */
internal class SupabaseChat(private val door: SupabaseDoor) : ChatBackend {
    /** One connection for every page that listens, which stays a moment when you go from one to the next. */
    private val news = ChatSignal(door::line).heard().shareIn(CoroutineScope(SupervisorJob() + Dispatchers.Default), SharingStarted.WhileSubscribed(1_000))

    override suspend fun conversations(most: Int, before: String?, words: String?): List<Conversation> = door.signedIn {
        val rows = door.rows(door.call("my_conversations", "p_before" to said(before), "p_limit" to JsonPrimitive(most), "p_search" to said(words?.trim()?.ifEmpty { null })))
        rows.mapNotNull(Conversation::of).also { if (it.isEmpty() && rows.isNotEmpty()) throw door.unreadable("rows", "No chat could be read") }
    }

    override suspend fun conversation(id: String): Conversation? = one("conversation", "p_conversation", id)

    override suspend fun clubChat(clubId: String): Conversation? = one("club_chat", "p_club", clubId)

    private suspend fun one(name: String, of: String, id: String): Conversation? = door.signedIn {
        val answer = read(door.call(name, of to JsonPrimitive(id)))
        if (answer == JsonNull) null else Conversation.of(answer) ?: throw door.unreadable(name, "The chat couldn't be read")
    }

    override suspend fun messages(id: String, from: ChatFrom?): ChatPage = door.signedIn {
        val answer = door.call("chat_messages", "p_conversation" to JsonPrimitive(id), "p_before" to said(from?.before), "p_before_id" to said(from?.beforeId), "p_limit" to JsonPrimitive(Chat.PAGE))
        ChatPage.of(read(answer)) ?: throw door.unreadable("chat_messages", "The messages couldn't be read")
    }

    override suspend fun chatWith(friendId: String): String = door.signedIn {
        (read(door.call("open_conversation", "p_friend" to JsonPrimitive(friendId))) as? JsonPrimitive)?.contentOrNull ?: throw door.unreadable("open_conversation", "The chat has no id")
    }

    override suspend fun sendMessage(id: String, clientId: String, words: String, replyTo: String?, bookId: String?) =
        tell("send_message", "p_conversation" to JsonPrimitive(id), "p_body" to JsonPrimitive(words), "p_client_id" to JsonPrimitive(clientId), "p_reply_to" to said(replyTo), "p_book" to said(bookId))

    override suspend fun editMessage(messageId: String, words: String) = tell("edit_message", "p_message" to JsonPrimitive(messageId), "p_body" to JsonPrimitive(words))
    override suspend fun deleteMessage(messageId: String) = tell("delete_message", "p_message" to JsonPrimitive(messageId))
    override suspend fun coverMessage(messageId: String, bookId: String) = tell("cover_message", "p_message" to JsonPrimitive(messageId), "p_book" to JsonPrimitive(bookId))
    override suspend fun uncoverMessage(messageId: String) = tell("uncover_message", "p_message" to JsonPrimitive(messageId))
    override suspend fun revealMessage(messageId: String) = tell("reveal_message", "p_message" to JsonPrimitive(messageId))
    override suspend fun reactToMessage(messageId: String, kind: String, on: Boolean) = tell("react_to_message", "p_message" to JsonPrimitive(messageId), "p_kind" to JsonPrimitive(kind), "p_on" to JsonPrimitive(on))
    override suspend fun hideMessage(messageId: String, hidden: Boolean) = tell("hide_message", "p_message" to JsonPrimitive(messageId), "p_hidden" to JsonPrimitive(hidden))
    override suspend fun readConversation(id: String) = tell("read_conversation", "p_conversation" to JsonPrimitive(id))
    override suspend fun muteConversation(id: String, muted: Boolean) = tell("mute_conversation", "p_conversation" to JsonPrimitive(id), "p_muted" to JsonPrimitive(muted))
    override suspend fun reportMessage(messageId: String, reason: ReportReason, details: String?) = door.report("message", messageId, reason, details)

    override suspend fun chatBooks(ids: List<String>): List<ChatBook> = if (ids.isEmpty()) emptyList() else door.signedIn {
        door.rows(door.client.from("books").select(Columns.raw(Reads.BOOK_CARD_COLUMNS)) { filter { isIn("id", ids) } }.data).mapNotNull(ChatBook::of)
    }

    override fun chatNews(): Flow<String?> = news

    private suspend fun tell(name: String, vararg params: Pair<String, JsonElement>) {
        door.signedIn { door.call(name, *params) }
    }

    private fun read(answer: String): JsonElement = door.json.parseToJsonElement(answer)
    private fun said(words: String?): JsonElement = words?.let(::JsonPrimitive) ?: JsonNull
}
