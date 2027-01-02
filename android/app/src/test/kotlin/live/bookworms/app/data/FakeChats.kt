package live.bookworms.app.data

import java.time.Instant
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import live.bookworms.rules.ChatBook
import live.bookworms.rules.ChatFrom
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatPage
import live.bookworms.rules.ChatReply
import live.bookworms.rules.ChatState
import live.bookworms.rules.ChatWriting
import live.bookworms.rules.Chat
import live.bookworms.rules.Conversation
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason

/** The database's side of messages, as far as the app can tell. */
class FakeChats : ChatBackend {
    lateinit var service: FakeBackend

    /** Yours, in any order. What was last said in one is read from [said]. */
    var all = listOf<Conversation>()

    /** By the chat's id, the oldest first. */
    var said = mapOf<String, List<ChatMessage>>()

    /** The books there are to share by a link. */
    var books = listOf<ChatBook>()
    var page = Chat.PAGE

    /** Tells whoever listens. */
    val news = MutableSharedFlow<String?>(extraBufferCapacity = 20)
    var listening = 0
        private set

    private fun refused() = BackendError(403, "42501", "not your conversation")
    private fun isOpen(one: Conversation) = one.friend?.id !in service.blockedIds
    private fun yours(id: String) = all.find { it.id == id && isOpen(it) } ?: throw refused()
    private fun shown(id: String) = said[id].orEmpty().filter { it.author?.id !in service.blockedIds }
    private fun Conversation.now() = shown(id).lastOrNull().let { copy(last = it, at = it?.at ?: at) }

    override suspend fun conversations(most: Int, before: String?, words: String?): List<Conversation> {
        val question = "chats $most $before $words"
        service.ask(question)
        return all.filter(::isOpen).map { it.now().copy(books = emptyList()) }.filter { it.isClub || it.last != null }.filter { words == null || words.lowercase() in it.name.lowercase() }
            .filter { before == null || it.at < before }.sortedByDescending { it.at }.take(most).also { service.after(question) }
    }

    override suspend fun conversation(id: String): Conversation? {
        service.ask("chat $id")
        return all.find { it.id == id && isOpen(it) }?.now().also { service.after("chat $id") }
    }

    override suspend fun clubChat(clubId: String): Conversation? {
        service.ask("clubChat $clubId")
        return all.find { it.club?.id == clubId }?.now()
    }

    override suspend fun messages(id: String, from: ChatFrom?): ChatPage {
        val question = "messages $id ${from?.beforeId}"
        service.ask(question)
        yours(id)
        val older = shown(id).filter { from == null || it.at < from.before || it.at == from.before && it.id < from.beforeId }
        val these = older.takeLast(page)
        return ChatPage(these.reversed(), these.firstOrNull()?.takeIf { older.size > page }?.let { ChatFrom(it.at, it.id) }).also { service.after(question) }
    }

    override suspend fun chatWith(friendId: String): String {
        service.ask("chatWith $friendId")
        all.find { it.friend?.id == friendId && isOpen(it) }?.let { return it.id }
        if (friendId !in service.friendIds || friendId in service.blockedIds) throw BackendError(403, "42501", "you can only message friends")
        val friend = service.somebody(friendId)
        all += Conversation("chat-$friendId", live.bookworms.rules.ChatKind.Friends, "${service.itIs}", friend = friend)
        return "chat-$friendId"
    }

    override suspend fun sendMessage(id: String, clientId: String, words: String, replyTo: String?, bookId: String?) = service.changing("send $id $clientId [$words] $replyTo $bookId") {
        if (said[id].orEmpty().any { it.clientId == clientId }) return@changing
        val one = yours(id)
        if (one.writing != ChatWriting.Yes) throw refused()
        val answers = replyTo?.let { asked -> said[id].orEmpty().find { it.id == asked && it.state != ChatState.Deleted } ?: throw BackendError(404, "P0002", "that message is gone") }
        val place = one.books.find { it.id == bookId }
        put(id, ChatMessage("m-new-${said.values.sumOf { it.size }}", "${service.itIs}", author = Person(ME, "sam_reads", "Sam"), body = words.trim(), clientId = clientId, book = place?.book, percent = place?.percent,
            reply = answers?.let { ChatReply(it.id, it.state, it.author?.displayName, it.body) }))
    }

    /** Somebody says this. Nobody is told of it. */
    fun put(id: String, message: ChatMessage) {
        said += id to said[id].orEmpty() + message
    }

    /** Ana answers, and the live signal says so. */
    suspend fun says(id: String, words: String, by: Person = service.somebody("ana"), at: Instant = service.itIs) {
        put(id, ChatMessage("m-new-${said.values.sumOf { it.size }}", "$at", author = by, body = words))
        all = all.map { if (it.id == id) it.copy(unread = it.unread + 1) else it }
        news.emit(id)
    }

    private fun change(messageId: String, how: (ChatMessage) -> ChatMessage) {
        if (said.values.flatten().none { it.id == messageId && it.state != ChatState.Deleted }) throw BackendError(404, "P0002", "that message is gone")
        said = said.mapValues { (_, all) -> all.map { if (it.id == messageId) how(it) else it } }
    }

    override suspend fun editMessage(messageId: String, words: String) = service.changing("edit $messageId [$words]") { change(messageId) { it.copy(body = words, editedAt = "${service.itIs}") } }
    override suspend fun deleteMessage(messageId: String) = service.changing("delete $messageId") { change(messageId) { it.copy(state = ChatState.Deleted, body = null, reactions = emptyList(), editedAt = null) } }
    override suspend fun coverMessage(messageId: String, bookId: String) = service.changing("cover $messageId $bookId") {
        val place = all.flatMap { it.books }.first { it.id == bookId }
        change(messageId) { it.copy(book = place.book, percent = place.percent, coveredByOther = it.author?.id != ME) }
    }

    override suspend fun uncoverMessage(messageId: String) = service.changing("uncover $messageId") { change(messageId) { it.copy(book = null, percent = null, coveredByOther = false) } }
    override suspend fun revealMessage(messageId: String) = service.changing("reveal $messageId") { change(messageId) { it.copy(state = ChatState.Open, body = "What was under it", canReveal = false) } }
    override suspend fun reactToMessage(messageId: String, kind: String, on: Boolean) = service.changing("react $messageId $kind $on") { change(messageId) { it.copy(reactions = Chat.toggled(it.reactions, kind, on)) } }
    override suspend fun hideMessage(messageId: String, hidden: Boolean) = service.changing("hide $messageId $hidden") { change(messageId) { it.copy(hidden = hidden) } }
    override suspend fun readConversation(id: String) = service.changing("read $id") { all = all.map { if (it.id == id) it.copy(unread = 0) else it } }
    override suspend fun muteConversation(id: String, muted: Boolean) = service.changing("mute $id $muted") { all = all.map { if (it.id == id) it.copy(muted = muted) else it } }
    override suspend fun reportMessage(messageId: String, reason: ReportReason, details: String?) = service.ask("reportMessage $messageId ${reason.key} $details")

    override suspend fun chatBooks(ids: List<String>): List<ChatBook> {
        service.ask("chatBooks ${ids.joinToString(" ")}")
        return books.filter { it.id in ids }
    }

    override fun chatNews(): Flow<String?> = kotlinx.coroutines.flow.flow {
        listening++
        try {
            news.collect { emit(it) }
        } finally {
            listening--
        }
    }
}
