package live.bookworms.app.messages

import androidx.compose.foundation.text.input.TextFieldState
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Instant
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.builtins.ListSerializer
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChatBackend
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Chat
import live.bookworms.rules.Conversation
import live.bookworms.rules.MeetingTimes

/**
 * Your chats as the list shows them: those whose name has the [words] you look for, or all of them without any.
 * [chats] is null until that's known. [trouble] when they couldn't be asked the last time. There are [more] than
 * these, and [adding] says that those are on their way.
 */
data class ChatsShown(
    val chats: List<Conversation>? = null, val words: String = "", val trouble: Old? = null, val more: Boolean = false, val adding: Boolean = false,
    /** The clubs where somebody you blocked said the last that's known, by the chat's id. */ val hushed: Set<String> = emptySet(),
)

/**
 * Every chat you're in, the newest first. It never gets shorter while you look: as many as show are asked for
 * again, and what's older than that stays. Nobody you blocked is in it, and what the phone keeps of a chat goes
 * once it isn't yours anymore. [counts]: counts once more what waits for you.
 */
class ChatsStore(
    private val backend: ChatBackend, private val friends: FriendStore, private val copies: SavedCopies, private val userId: String, private val notes: Notes,
    private val counts: suspend () -> Unit,
) : ViewModel() {
    /** What was answered for these [words], one question at a time. An answer only ever lands on what it was asked for. */
    private class Found(val words: String) {
        val turn = Mutex()
        var rows: List<Conversation>? = null
        var more = false
        var trouble: Old? = null
        var adding = false
    }

    private val all = Found("")
    private var now = all

    /** What the list shows while what you look for is on its way. */
    private var last = all

    private val drawn = MutableStateFlow(ChatsShown())
    val shown: StateFlow<ChatsShown> = drawn.asStateFlow()

    /** What you look for, as you type it. It stays while you look at something else. */
    val text = TextFieldState()

    private val told = MutableSharedFlow<Conversation>(extraBufferCapacity = 20)

    /** A chat you read or muted on its own page. */
    val changed: SharedFlow<Conversation> = told.asSharedFlow()

    /** When you did (Ticks), and how it was then. What was asked before that doesn't know of it. */
    private val marks = HashMap<String, Pair<Long, Conversation>>()
    private var kept: List<Conversation>? = null
    private var writing: Job? = null
    private var searching: Job? = null

    private val fromLastTime = viewModelScope.launch {
        // An empty one would say that there are none before it was asked.
        copies.read(userId, COPY, ListSerializer(Conversation.serializer()))?.ifEmpty { null }?.let {
            if (all.rows == null) {
                all.rows = it
                kept = it
                draw()
            }
        }
    }

    init {
        viewModelScope.launch { friends.lists.filterNotNull().collect { draw() } }
        viewModelScope.launch {
            // Only once the database has it: one that couldn't be blocked is back with everything.
            combine(friends.lists, friends.saved) { lists, saved -> lists?.blocked.orEmpty().mapNotNullTo(HashSet()) { person -> person.id.takeIf { it !in saved } } }.distinctUntilChanged().collect { gone ->
                if (gone.isNotEmpty()) forget { it.conversation.friend?.id in gone }
            }
        }
    }

    /** The chat you have with somebody, as far as that's known. */
    fun of(personId: String): String? = visible(all.rows)?.find { it.friend?.id == personId }?.id

    /** Asks now, and again with all news, for as long as the list is there. */
    suspend fun watch() = coroutineScope {
        // Listening first, or what comes while it's being asked would be missed.
        launch(start = CoroutineStart.UNDISPATCHED) {
            backend.chatNews().conflate().collect {
                load()
                counts()
            }
        }
        load()
    }

    /** Each time it comes up. What can't be asked stays as it was. */
    suspend fun load() = viewModelScope.launch {
        fromLastTime.join()
        friends.load()
        val one = now
        one.turn.withLock { ask(one) }
    }.join()

    /** Those before the ones that show. */
    suspend fun more() = viewModelScope.launch {
        val one = now
        if (one.adding || !one.more) return@launch
        one.adding = true
        draw()
        one.turn.withLock {
            try {
                val rows = one.rows.orEmpty()
                val page = backend.conversations(Chat.LIST, rows.lastOrNull()?.at, one.words.ifEmpty { null })
                val here = rows.mapTo(HashSet()) { it.id }
                one.rows = rows + page.filter { it.id !in here }
                one.more = page.size >= Chat.LIST
            } catch (e: BackendError) {
                notes.show("Couldn't load your messages. Try again.".unlessOffline(e))
            } finally {
                one.adding = false
                draw()
            }
        }
    }.join()

    /** Looks for the chats whose name has these [words], once you've stopped typing. */
    fun find(words: String) {
        val typed = words.trim()
        if (typed == now.words) return
        searching?.cancel()
        if (typed.isEmpty()) {
            now = all
            return draw()
        }
        val one = Found(typed)
        now = one
        searching = viewModelScope.launch {
            delay(PAUSE)
            one.turn.withLock { ask(one) }
        }
    }

    private suspend fun ask(one: Found) {
        val at = Ticks.next()
        val most = one.rows.orEmpty().size.coerceIn(Chat.LIST, MOST)
        try {
            val page = backend.conversations(most, null, one.words.ifEmpty { null }).map { it.since(at) }
            val full = page.size >= most
            val end = page.lastOrNull()?.at?.let(MeetingTimes::moment)
            val here = page.mapTo(HashSet()) { it.id }
            // They're further down than it goes.
            val older = if (full && end != null) one.rows.orEmpty().filter { it.id !in here && it.isBefore(end) } else emptyList()
            one.more = full && (older.isEmpty() || one.more)
            one.rows = page + older
            one.trouble = null
            if (one === all) forget { copy -> copy.conversation.id !in here && (!full || end != null && !copy.conversation.isBefore(end)) && (copy.conversation.isClub || copy.said.messages.isNotEmpty()) }
        } catch (e: BackendError) {
            one.trouble = if (e.isOffline) Old.Offline else Old.Failed
        }
        draw()
    }

    private fun Conversation.isBefore(end: Instant) = MeetingTimes.moment(at)?.let { it <= end } ?: false

    /** As you left it, when that was after it was asked for. */
    private fun Conversation.since(asked: Long) = marks[id]?.takeIf { asked < it.first }?.let { (_, left) -> copy(unread = left.unread, muted = left.muted) } ?: this

    /** You read or muted a [conversation] on its own page. */
    suspend fun told(conversation: Conversation) {
        marks[conversation.id] = Ticks.next() to conversation
        for (one in setOf(all, now)) one.rows = one.rows?.map { if (it.id == conversation.id) it.since(0) else it }
        draw()
        told.emit(conversation)
        counts()
    }

    private fun visible(rows: List<Conversation>?): List<Conversation>? {
        val blocked = friends.lists.value?.blocked?.mapTo(HashSet()) { it.id } ?: return null
        return if (blocked.isEmpty()) rows else rows?.filter { it.friend?.id !in blocked }
    }

    private fun draw() {
        keep()
        if (now.rows != null || now.trouble != null) last = now
        val rows = visible(last.rows)
        // Without your friends' lists nobody knows whom you blocked.
        val trouble = last.trouble ?: if (friends.lists.value == null) friends.trouble.value else null
        val blocked = friends.lists.value?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        drawn.value = ChatsShown(rows, last.words, trouble, last.more && rows != null, last.adding, rows.orEmpty().filter { it.last?.author?.id in blocked }.mapTo(HashSet()) { it.id })
    }

    private fun keep() {
        val rows = visible(all.rows)?.take(Chat.LIST) ?: return
        if (rows == kept) return
        kept = rows
        writing?.cancel()
        writing = viewModelScope.launch { copies.write(userId, COPY, ListSerializer(Conversation.serializer()), rows) }
    }

    /** What the phone has of the chats this is true for. */
    private suspend fun forget(which: (ChatCopy) -> Boolean) {
        for (name in copies.names(userId, ChatModel.copyOf(""))) if (copies.read(userId, name, ChatCopy.serializer())?.let(which) == true) copies.remove(userId, name)
    }

    private companion object {
        const val COPY = "chats"

        /** How many the database gives at once. */
        const val MOST = 100

        /** How long after the last letter it's looked for. */
        const val PAUSE = 250L
    }
}
