package live.bookworms.app.notifications

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.builtins.ListSerializer
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.NotificationsBackend
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Badges
import live.bookworms.rules.Notification
import live.bookworms.rules.Seen

/** What's new, as the pages show it. [rows] is null until it's known, and [old] says that it couldn't be asked the last time. */
data class News(val rows: List<Notification>? = null, val badges: Badges = Badges(), val old: Old? = null)

/**
 * What's new for you and how much of it, for every page, and the only thing that marks it read.
 * What you read isn't new at once: it's laid over what the database last said until that's saved,
 * and taken away when it couldn't be. Nothing shows of whoever you blocked, which the database
 * leaves to the app, and it's marked read: unread it would count again once it's older than the list.
 *
 * Saving goes on when the page that asked for it goes away, and ends when you sign out.
 */
class NotificationStore(
    private val backend: NotificationsBackend,
    private val friends: FriendStore,
    private val copies: SavedCopies,
    private val userId: String,
    private val notes: Notes,
    private val clock: () -> Instant = Instant::now,
) : ViewModel() {
    /** Being saved as read. */
    private class Reading(val everything: Boolean = false, val has: (Notification) -> Boolean) {
        fun off(counts: Badges, rows: List<Notification>) = if (everything) Badges(messages = counts.messages) else counts.without(rows.filter(has))
    }

    private var known: List<Notification>? = null
    private var counted: Badges? = null
    private var trouble: Old? = null
    private val reading = mutableListOf<Reading>()

    private val drawn = MutableStateFlow(News())
    val now: StateFlow<News> = drawn.asStateFlow()

    private val more = MutableSharedFlow<Badges>(extraBufferCapacity = 8)

    /** By how much it grew, each time it did since the app started. Whoever shows what that's about asks for it again. */
    val grown: SharedFlow<Badges> = more.asSharedFlow()

    private val cheers = MutableSharedFlow<Unit>(extraBufferCapacity = 1)

    /** News of a cheer was read, which puts the cheers on Home away. */
    val cheersRead: SharedFlow<Unit> = cheers.asSharedFlow()

    /** One question or change at a time, so an answer always knows what was read before it. */
    private val turn = Mutex()
    private var loadedAt: Instant? = null
    private var kept: List<Notification>? = null
    private var writing: Job? = null

    private val fromLastTime = viewModelScope.launch {
        // An empty one would say that there's nothing before it was asked.
        copies.read(userId, COPY, ListSerializer(Notification.serializer()))?.ifEmpty { null }?.let {
            if (known == null) {
                known = it
                kept = it
                draw()
            }
        }
    }

    init {
        viewModelScope.launch { friends.lists.filterNotNull().collect { draw() } }
    }

    /** Not again when it was just asked, unless [force]. What can't be asked stays as it was. */
    suspend fun load(force: Boolean = false) = viewModelScope.launch {
        fromLastTime.join()
        turn.withLock {
            val last = loadedAt
            if (force || last == null || Duration.between(last, clock()) >= FriendStore.GAP) ask()
        }
    }.join()

    private suspend fun ask() {
        trouble = null
        coroutineScope {
            val people = async { friends.load() }
            val list = part { backend.notifications(Notification.MOST) }
            val counts = part { backend.badges() }
            list.await()?.let { known = it }
            people.await()
            counts.await()?.let(::count)
        }
        if (friends.lists.value == null) trouble = friends.trouble.value ?: trouble
        if (trouble == null) loadedAt = clock()
        draw()
        val theirs = blocked()?.let { all -> known.orEmpty().filter { it.isUnread && it.isFrom(all) }.map { it.id } }.orEmpty()
        if (theirs.isNotEmpty()) save(Reading { it.id in theirs }, null) { backend.markRead(theirs) }
    }

    private fun blocked(): Set<String>? = friends.lists.value?.blocked?.mapTo(HashSet()) { it.id }

    private fun <T : Any> CoroutineScope.part(ask: suspend () -> T) = async {
        try {
            ask()
        } catch (e: BackendError) {
            trouble = trouble ?: if (e.isOffline) Old.Offline else Old.Failed
            null
        }
    }

    private fun count(fresh: Badges) {
        val before = counted
        counted = fresh
        before?.let(fresh::over)?.let(more::tryEmit)
    }

    private fun draw() {
        val blocked = blocked()
        if (blocked == null) {
            drawn.value = News(old = trouble)
            return
        }
        val (hidden, seen) = known.orEmpty().partition { it.isFrom(blocked) }
        if (known != null) keep(seen)
        val badges = reading.fold(counted.orNone().without(hidden)) { counts, one -> one.off(counts, seen) }
        drawn.value = News(seen.takeIf { known != null }?.map { row -> if (reading.any { it.has(row) }) row.read() else row }, badges, trouble)
    }

    private fun Badges?.orNone() = this ?: Badges()
    private fun Notification.read() = if (isUnread) copy(readAt = "${clock()}") else this

    private fun keep(rows: List<Notification>) {
        if (rows == kept) return
        kept = rows
        writing?.cancel()
        writing = viewModelScope.launch { copies.write(userId, COPY, ListSerializer(Notification.serializer()), rows) }
    }

    // Reading

    fun read(row: Notification) {
        if (now.value.rows?.find { it.id == row.id }?.isUnread == true) save(Reading { it.id == row.id }, "Couldn't mark that read. Try again.") { backend.markRead(listOf(row.id)) }
    }

    /** Also what's older than the list goes back. */
    fun readAll() = save(Reading(everything = true) { true }, "Couldn't mark those read. Try again.") { backend.markRead(null) }

    /** A page shows what some of it is about. Nobody asked for that to be marked, so nothing is said when it fails. */
    fun seen(where: Seen) = save(Reading(has = where::has), null) { backend.markSeen(where) }

    /** You put the cheers on Home away, and the database read their news with that. */
    fun cheersCleared() {
        viewModelScope.launch { turn.withLock { done(Reading { it.isCheer }) } }
    }

    private fun save(what: Reading, failed: String?, mark: suspend () -> Int) {
        reading += what
        draw()
        viewModelScope.launch {
            turn.withLock {
                try {
                    var left = 0
                    twice { left = mark() }
                    val cheered = known.orEmpty().any { it.isUnread && it.isCheer && what.has(it) }
                    reading -= what
                    done(what)
                    if (cheered) cheers.tryEmit(Unit)
                    // Something came in since, or went on another device.
                    val counts = counted?.unread
                    if (counts != null && left > counts) ask() else if (counts != left) recount()
                } catch (e: BackendError) {
                    reading -= what
                    draw()
                    failed?.let { notes.show(it.unlessOffline(e)) }
                }
            }
        }
    }

    /** The database has it as read. */
    private fun done(what: Reading) {
        counted = counted?.let { what.off(it, known.orEmpty()) }
        known = known?.map { if (what.has(it)) it.read() else it }
        draw()
    }

    private suspend fun recount() {
        try {
            count(backend.badges())
            draw()
        } catch (_: BackendError) {
        }
    }

    private companion object {
        const val COPY = "notifications"
    }
}
