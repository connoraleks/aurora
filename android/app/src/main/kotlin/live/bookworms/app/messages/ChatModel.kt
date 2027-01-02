package live.bookworms.app.messages

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.util.UUID
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import live.bookworms.app.book.reported
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChatBackend
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.friends.FriendLists
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Tapped
import live.bookworms.app.friends.Taps
import live.bookworms.app.friends.Ticks
import live.bookworms.app.friends.on
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Chat
import live.bookworms.rules.ChatBook
import live.bookworms.rules.ChatFrom
import live.bookworms.rules.ChatLinks
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatPlace
import live.bookworms.rules.ChatReply
import live.bookworms.rules.ChatWriting
import live.bookworms.rules.Conversation
import live.bookworms.rules.LoadedChat
import live.bookworms.rules.ReportReason
import live.bookworms.rules.Words

/** A message of yours that isn't in the chat yet. [clientId] stays the same for every try, so it can't arrive twice. */
@Serializable
data class Outgoing(
    val clientId: String, val body: String, val replyTo: ChatReply? = null, val book: ChatBook? = null,
    /** Why it wasn't sent. Null while it's going. */ val problem: String? = null,
    /** The database has it, and only the chat doesn't yet. */ val sent: Boolean = false,
)

/** The messages before the ones that show. */
enum class Older { None, More, Asking, Failed }

/**
 * A chat as it's known: [said] is null until then. [gone]: it isn't open to you, or not anymore. [trouble] when it
 * couldn't be asked the last time. [cards] has the books shared in it by a link, with null for one you can't read.
 */
data class ChatShown(
    val conversation: Conversation? = null, val said: LoadedChat? = null, val going: List<Outgoing> = emptyList(), val cards: Map<String, ChatBook?> = emptyMap(),
    val trouble: Old? = null, val gone: Boolean = false, val older: Older = Older.None,
) {
    val canWrite: Boolean get() = conversation?.writing == ChatWriting.Yes

    /** The chat's own book for the one you picked, with how far you are in it now. */
    fun picked(about: ChatPlace?): ChatPlace? = about?.let { one -> conversation?.books?.find { it.id == one.id } }
}

/** What's kept of a chat on the phone: its newest page, and what hasn't gone out. */
@Serializable
internal data class ChatCopy(val conversation: Conversation, val said: LoadedChat, val going: List<Outgoing> = emptyList())

/**
 * One conversation, by its [id]. What you send goes out in the order you wrote it, goes on when its page closes, and
 * ends when you sign out; what couldn't go stays here, and on the phone, until you send it again or take it back.
 * Nothing shows of whoever you blocked. [told] hears how it is once you've read it or muted it, for what's said of it elsewhere.
 */
class ChatModel(
    private val backend: ChatBackend, private val copies: SavedCopies, private val userId: String, private val friends: FriendStore, val notes: Notes,
    val id: String, private val told: suspend (Conversation) -> Unit,
) : ViewModel() {
    /** [at]: when the newest page was asked for (Ticks). */
    private data class Known(val shown: ChatShown = ChatShown(), val at: Long = 0, /** From the phone, and not asked since. */ val copied: Boolean = false)

    /** A reaction of yours. */
    private data class Mark(val messageId: String, val kind: String)

    private val known = MutableStateFlow(Known())
    private val laid = MutableStateFlow(emptyMap<Mark, Tapped<Boolean>>())

    /** Whom you blocked, each with the name they go by. Null until that's known. */
    private val blocked = friends.lists.map { it.blocked() }.distinctUntilChanged()

    val state: StateFlow<ChatShown> = combine(known, laid, blocked, friends.trouble, ::draw).stateIn(viewModelScope, SharingStarted.Eagerly, ChatShown())

    // What you're writing. It stays while you look at something else.
    val draft = TextFieldState()

    /** The book that's picked for it, and for those after it. One that isn't among the chat's own anymore counts for nothing. */
    var about by mutableStateOf<ChatPlace?>(null)
    var replyTo by mutableStateOf<ChatMessage?>(null)

    @Serializable
    private data class Written(val words: String, val about: ChatPlace? = null, val replyTo: ChatMessage? = null)

    /** A page has shown it since the app was opened, so what you're writing is here. */
    private var opened = false

    /** What you're writing, for when Android closes the app. */
    internal fun kept(): String = Json.encodeToString(Written(draft.text.toString(), about, replyTo)).also { opened = true }

    /** A page of it is there, with what it [kept] from before. That may be old: another page can have sent it since. */
    internal fun back(kept: String?) {
        if (opened) return
        opened = true
        val was = Json.decodeFromString<Written>(kept ?: return)
        draft.setTextAndPlaceCursorAtEnd(was.words)
        about = was.about
        replyTo = was.replyTo
    }

    private val fromLastTime = viewModelScope.launch {
        val copy = copies.read(userId, copyOf(id), ChatCopy.serializer()) ?: return@launch
        // Nobody knows whether it went. Under the same id it can go once more.
        val going = copy.going.filter { !it.sent }.map { it.copy(problem = it.problem ?: Chat.sendProblem(null, offline = false)) }
        known.update { if (it.shown.said != null) it else Known(ChatShown(copy.conversation, copy.said, going), copied = true) }
    }

    init {
        // Whoever you block is off the page at once, and out of its copy.
        viewModelScope.launch {
            var before: Known? = null
            blocked.collect { all ->
                val friend = (before ?: known.value).shown.conversation?.friend?.id
                if (all == null) return@collect
                if (friend in all) {
                    if (before == null) before = known.value
                    return@collect close()
                }
                // They aren't after all, such as when it couldn't be saved. What hadn't gone by then waits for your word.
                before?.let { was ->
                    known.value = was.copy(shown = was.shown.copy(going = was.shown.going.map { it.copy(problem = it.problem ?: Chat.sendProblem(null, false)) }))
                    before = null
                    again()
                }
                // What you answered them goes without their words.
                if (replyTo?.author?.id in all) replyTo = null
                if (all.isNotEmpty()) known.update { now -> now.copy(shown = now.shown.copy(going = now.shown.going.map { if (it.replyTo?.authorName in all.values) it.copy(replyTo = null) else it })) }
                if (known.value.shown.conversation != null) keep()
            }
        }
    }

    private fun draw(known: Known, laid: Map<Mark, Tapped<Boolean>>, blocked: Map<String, String>?, unknown: Old?): ChatShown {
        // Until it's known whom you blocked nobody's words show.
        if (blocked == null) return ChatShown(trouble = known.shown.trouble ?: unknown, gone = known.shown.gone)
        val newer = laid.filterValues { it.isNewerThan(known.at) }.entries.groupBy({ it.key.messageId }, { it.key.kind to it.value.on })
        return known.shown.copy(said = known.shown.said?.without(blocked)?.let { said ->
            if (newer.isEmpty()) said else said.copy(messages = said.messages.map { one -> newer[one.id]?.let { one.reacted(it) } ?: one })
        })
    }

    private fun FriendLists?.blocked() = this?.blocked?.associate { it.id to it.displayName }

    /** Without what they wrote, and without what others quote of it. A quote only says whose it is by the name. */
    private fun LoadedChat.without(blocked: Map<String, String>): LoadedChat {
        if (blocked.isEmpty()) return this
        val (theirs, others) = messages.partition { it.author?.id in blocked }
        val ids = theirs.mapTo(HashSet()) { it.id }
        return copy(messages = others.map { one -> if (one.reply?.let { it.id in ids || it.authorName in blocked.values } == true) one.copy(reply = null) else one })
    }

    // Reading

    private var running: Job? = null
    private var wanted = false
    private var wantsAll = false

    /** How the conversation itself stands couldn't be asked the last time. */
    private var headerOld = false

    /** Asks now, and again with all news, for as long as the page is there. */
    suspend fun watch() = coroutineScope {
        // Listening first, or what comes while it's being asked would be missed.
        launch(start = CoroutineStart.UNDISPATCHED) { backend.chatNews().collect { launch { heard(it) } } }
        load()
    }

    /** Something is new in a [conversation], or null for any of them. */
    suspend fun heard(conversation: String?) {
        if (!known.value.shown.gone && (conversation == null || conversation == id)) ask(all = conversation == null)
    }

    /** Each time the page comes up. */
    suspend fun load() = viewModelScope.launch {
        fromLastTime.join()
        friends.load()
        ask(all = true)
    }.join()

    fun again() {
        viewModelScope.launch { load() }
    }

    /** One at a time, so an older answer never comes after a newer one. What's wanted while it runs is asked for once after it. */
    private suspend fun ask(all: Boolean) {
        wanted = true
        wantsAll = wantsAll || all
        val job = running ?: viewModelScope.launch(start = CoroutineStart.LAZY) {
            try {
                while (wanted) {
                    val everything = wantsAll || headerOld || known.value.shown.conversation == null
                    wanted = false
                    wantsAll = false
                    fetch(everything)
                }
            } finally {
                running = null
            }
        }.also { running = it }
        job.join()
    }

    private suspend fun fetch(all: Boolean) = coroutineScope {
        val at = Ticks.next()
        val before = known.value.shown.going.filter { it.sent }.mapTo(HashSet()) { it.clientId }
        val friend = known.value.shown.conversation?.friend?.id
        var trouble: Old? = null
        fun failed(e: BackendError) {
            trouble = trouble ?: if (e.isOffline) Old.Offline else Old.Failed
        }
        val header = if (!all) null else async {
            try {
                listOf(backend.conversation(id))
            } catch (e: BackendError) {
                failed(e)
                null
            }
        }
        val page = try {
            backend.messages(id)
        } catch (e: BackendError) {
            if (e.code == ClubCareBackend.NOT_YOURS) {
                header?.cancel()
                return@coroutineScope close()
            }
            failed(e)
            null
        }
        val conversation = header?.await()
        if (conversation != null && conversation.single() == null) return@coroutineScope close()
        headerOld = all && conversation == null
        // Before the messages show, so a card doesn't push the chat about when it comes in.
        val cards = page?.messages.orEmpty().let { books(it) }
        // They may have been blocked while it was being asked.
        if (friend.isBlocked() || conversation?.single()?.friend?.id.isBlocked()) return@coroutineScope close()
        known.update { was ->
            val said = if (page == null) was.shown.said else was.shown.said.takeIf { !was.copied }?.latest(page) ?: LoadedChat.of(page)
            val here = said?.messages.orEmpty().mapNotNullTo(HashSet()) { it.clientId }
            Known(
                was.shown.copy(
                    conversation = conversation?.single() ?: was.shown.conversation, said = said, cards = was.shown.cards + cards, trouble = trouble, gone = false,
                    going = was.shown.going.filter { it.clientId !in here && !(page != null && it.clientId in before) },
                    older = if (said?.next == null) Older.None else was.shown.older.takeIf { it == Older.Asking || it == Older.Failed } ?: Older.More,
                ),
                at = if (page == null) was.at else at, copied = was.copied && page == null,
            )
        }
        keep()
    }

    private fun String?.isBlocked() = this != null && friends.lists.value?.blocked?.any { it.id == this } == true

    /** The books [messages] share and nobody has asked for yet. When they can't be had the links stay links. */
    private suspend fun books(messages: List<ChatMessage>): Map<String, ChatBook?> {
        val ids = messages.mapNotNull { it.body?.let(ChatLinks::shared)?.id }.distinct() - known.value.shown.cards.keys
        if (ids.isEmpty()) return emptyMap()
        return try {
            backend.chatBooks(ids).associateBy { it.id }.let { found -> ids.associateWith { found[it] } }
        } catch (_: BackendError) {
            emptyMap()
        }
    }

    /** It isn't yours to see: what it held goes, and what was waiting to go out with it. */
    private suspend fun close() {
        known.value = Known(ChatShown(gone = true))
        copies.remove(userId, copyOf(id))
    }

    private suspend fun keep() {
        val now = known.value.shown
        val said = now.said?.without(friends.lists.value.blocked() ?: return) ?: return
        val newest = said.messages.takeLast(Chat.PAGE)
        val next = if (newest.size == said.messages.size) said.next else newest.first().let { ChatFrom(it.at, it.id) }
        copies.write(userId, copyOf(id), ChatCopy.serializer(), ChatCopy(now.conversation ?: return, LoadedChat(newest, next), now.going))
    }

    private fun older(to: Older) = known.update { it.copy(shown = it.shown.copy(older = to)) }

    /** The messages before the ones that are here. */
    suspend fun earlier() = viewModelScope.launch {
        val from = known.value.shown.said?.next ?: return@launch
        if (known.value.shown.older == Older.Asking) return@launch
        older(Older.Asking)
        try {
            val page = backend.messages(id, from)
            val cards = books(page.messages)
            known.update { was ->
                // The news may have started the chat over meanwhile.
                val said = was.shown.said?.let { if (it.next == from) it.older(page) else it }
                was.copy(shown = was.shown.copy(said = said, cards = was.shown.cards + cards, older = if (said?.next == null) Older.None else Older.More))
            }
        } catch (e: BackendError) {
            older(if (known.value.shown.said?.next == null) Older.None else Older.Failed)
            if (!known.value.shown.gone) notes.show("Couldn't load earlier messages. Try again.".unlessOffline(e))
        }
    }.join()

    private var seen: String? = null

    /** The newest message, once it's known to be: what the phone kept from last time may be behind. */
    val newest: Flow<String?> = known.map { now -> now.shown.said?.messages?.lastOrNull()?.id.takeIf { !now.copied } }.distinctUntilChanged()

    /** The newest message is on the screen, in front of you. */
    suspend fun read() = viewModelScope.launch {
        val newest = known.value.shown.said?.messages?.lastOrNull()?.id ?: return@launch
        if (newest == seen || known.value.copied) return@launch
        seen = newest
        try {
            twice { backend.readConversation(id) }
            known.update { it.copy(shown = it.shown.copy(conversation = it.shown.conversation?.copy(unread = 0))) }
            known.value.shown.conversation?.let { told(it) }
        } catch (_: BackendError) {
            if (seen == newest) seen = null
        }
    }.join()

    // Writing

    /** The first in, the first out. */
    private val line = Mutex()

    /** What you wrote. False when it can't go: nothing there, too much of it, or you can't write here. */
    fun send(): Boolean {
        val words = draft.text.toString().trim()
        if (words.isEmpty() || Words.length(words) > Chat.LIMIT || !state.value.canWrite) return false
        val one = Outgoing(UUID.randomUUID().toString(), words, replyTo?.let { ChatReply(it.id, it.state, it.authorName, it.body) }, state.value.picked(about)?.book)
        draft.clearText()
        replyTo = null
        known.update { it.copy(shown = it.shown.copy(going = it.shown.going + one)) }
        deliver(one.clientId)
        return true
    }

    /** Once more, under the same id. */
    fun again(one: Outgoing) {
        if (known.value.shown.going.none { it.clientId == one.clientId && it.problem != null }) return
        set(one.clientId) { it.copy(problem = null) }
        deliver(one.clientId)
    }

    /** It wasn't sent, and it won't be. */
    fun drop(one: Outgoing) {
        known.update { it.copy(shown = it.shown.copy(going = it.shown.going.filter { going -> going.clientId != one.clientId || going.problem == null })) }
        viewModelScope.launch { keep() }
    }

    private fun set(clientId: String, how: (Outgoing) -> Outgoing) = known.update { it.copy(shown = it.shown.copy(going = it.shown.going.map { one -> if (one.clientId == clientId) how(one) else one })) }

    private fun deliver(clientId: String) = viewModelScope.launch {
        // On the phone before it goes: the app can be closed at any moment.
        keep()
        line.withLock {
            val one = known.value.shown.going.find { it.clientId == clientId && it.problem == null } ?: return@withLock
            try {
                twice { backend.sendMessage(id, one.clientId, one.body, one.replyTo?.id, one.book?.id) }
                set(clientId) { it.copy(sent = true) }
                ask(all = false)
            } catch (e: BackendError) {
                // What it answered is gone, so the next try answers nothing.
                set(clientId) { it.copy(problem = Chat.sendProblem(e.code, e.isOffline), replyTo = it.replyTo.takeIf { e.code != GONE }) }
                keep()
                // Not allowed anymore: the chat says why. Not known: it may be there after all.
                if (e.code == ClubCareBackend.NOT_YOURS) ask(all = true) else if (e.isUnsure) ask(all = false)
            }
        }
    }

    // Changing

    private val taps = Taps<Mark, Boolean>(viewModelScope, notes, "Couldn't save your reaction. Try again.", { mark, what -> laid.update { if (what == null) it - mark else it + (mark to what) } }) { mark, on ->
        try {
            backend.reactToMessage(mark.messageId, mark.kind, on)
        } catch (e: BackendError) {
            if (e.code == GONE || e.code == ClubCareBackend.NOT_YOURS) viewModelScope.launch { ask(all = true) }
            throw e
        }
        // Part of the message from now on, also when it's too far back to be asked for again.
        known.update { was -> was.copy(shown = was.shown.copy(said = was.shown.said?.run { copy(messages = messages.map { if (it.id == mark.messageId) it.reacted(listOf(mark.kind to on)) else it }) })) }
    }

    fun react(message: ChatMessage, kind: String, on: Boolean) = taps.tap(Mark(message.id, kind), on)

    private fun ChatMessage.reacted(given: List<Pair<String, Boolean>>) = copy(reactions = given.fold(reactions) { all, (kind, on) -> Chat.toggled(all, kind, on) })

    /** Keeps it covered from whoever isn't as far in the [bookId] as you are. */
    fun cover(message: ChatMessage, bookId: String) = said { change(message, "Couldn't cover that message. Try again.") { backend.coverMessage(message.id, bookId) } }
    fun uncover(message: ChatMessage) = said { change(message, "Couldn't uncover that message. Try again.") { backend.uncoverMessage(message.id) } }

    /** For you alone. */
    fun reveal(message: ChatMessage) = said { change(message, "Couldn't show that message. Try again.") { backend.revealMessage(message.id) } }
    fun hide(message: ChatMessage, hidden: Boolean) = said { change(message, "Couldn't change that. Try again.") { backend.hideMessage(message.id, hidden) } }

    suspend fun edit(message: ChatMessage, words: String): Outcome = viewModelScope.outlasting(notes) { change(message, "Couldn't save that edit. Try again.") { backend.editMessage(message.id, words.trim()) } }

    /** One that's gone already is what you wanted. */
    suspend fun delete(message: ChatMessage): Outcome = viewModelScope.outlasting(notes) {
        change(message, "Couldn't delete that message. Try again.") {
            try {
                backend.deleteMessage(message.id)
            } catch (e: BackendError) {
                if (e.code != GONE) throw e
            }
        }
    }

    fun mute(muted: Boolean) = said {
        try {
            twice { backend.muteConversation(id, muted) }
            known.update { it.copy(shown = it.shown.copy(conversation = it.shown.conversation?.copy(muted = muted))) }
            keep()
            known.value.shown.conversation?.let { told(it) }
            Outcome.Saved
        } catch (e: BackendError) {
            if (e.code == ClubCareBackend.NOT_YOURS) ask(all = true)
            Outcome.Failed("Couldn't change that. Try again.".unlessOffline(e))
        }
    }

    /** Whoever you write with here, which closes the chat. */
    suspend fun block(): Outcome = known.value.shown.conversation?.friend?.let { friends.block(it) } ?: Outcome.Busy

    suspend fun report(message: ChatMessage, reason: ReportReason, details: String): Outcome = reported { backend.reportMessage(message.id, reason, details.trim().ifEmpty { null }) }

    /** What a menu starts has nowhere to say that it failed but the note. */
    private fun said(work: suspend () -> Outcome) {
        viewModelScope.launch { (work() as? Outcome.Failed)?.let { notes.show(it.words) } }
    }

    /** Changes [message], and then shows it as the database has it. */
    private suspend fun change(message: ChatMessage, failed: String, save: suspend () -> Unit): Outcome {
        val wrong = try {
            twice(save)
            null
        } catch (e: BackendError) {
            e
        }
        ask(all = wrong?.code == ClubCareBackend.NOT_YOURS)
        known.value.shown.said?.around(message.id)?.let { from ->
            try {
                val page = backend.messages(id, from)
                known.update { was -> was.copy(shown = was.shown.copy(said = was.shown.said?.again(page))) }
            } catch (_: BackendError) {
                // The newest say by themselves that they're old, and one far back is asked for with them the next time.
            }
        }
        return if (wrong == null) Outcome.Saved else Outcome.Failed(if (wrong.code == GONE) "That message is gone." else failed.unlessOffline(wrong))
    }

    internal companion object {
        /** What the database says of a message that was deleted, or isn't yours to see anymore. */
        private const val GONE = "P0002"

        fun copyOf(id: String) = "chat $id"
    }
}
