package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FriendLog
import live.bookworms.app.data.Friendship
import live.bookworms.app.data.Friendships
import live.bookworms.app.data.PeopleBackend
import live.bookworms.app.data.ReadingNow
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.SuggestedFriend
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.usage.Counts
import live.bookworms.app.usage.NoCounts
import live.bookworms.rules.Days
import live.bookworms.rules.FriendBook
import live.bookworms.rules.FriendStatus
import live.bookworms.rules.Friends
import live.bookworms.rules.Person
import live.bookworms.rules.Signal
import live.bookworms.rules.Words

/** Where you and somebody stand. The id is what the database calls the two of you. */
sealed interface Standing {
    data class Friend(val id: String) : Standing

    data class AsksYou(val id: String) : Standing

    /** Null until the database has taken it. */
    data class Asked(val id: String?) : Standing

    data object Blocked : Standing

    data object None : Standing

    /** Nobody has said yet. */
    data object Unknown : Standing
}

/** Your people, as the lists show them. */
class FriendLists(
    /** The newest first. [at] has them in the order they show. */
    val friends: List<Person>,
    val incoming: List<Person>,
    val outgoing: List<Person>,
    val blocked: List<Person>,
    val suggested: List<SuggestedFriend>,
    private val reading: List<ReadingNow>,
    private val logs: List<FriendLog>,
    private val around: Map<String, String>,
    private val standings: Map<String, Standing>,
) {
    fun standing(personId: String): Standing = standings[personId] ?: Standing.None

    /** The books your friends are in, the one logged last first, each with who said so last. */
    fun booksTheyreIn(most: Int): List<Pair<FriendBook, Person>> {
        val who = friends.associateBy { it.id }
        return logs.distinctBy { it.userId to it.book.id }.filter { it.percent < 100 && it.userId in who }.distinctBy { it.book.id }.take(most).map { it.book to who.getValue(it.userId) }
    }

    /** Your friends and what they're up to at that moment: a book that nobody turned a page of for a while isn't being read. */
    class Moment(val friends: List<Person>, val statuses: Map<String, FriendStatus>)

    fun at(now: Instant): Moment {
        val ids = friends.mapTo(HashSet()) { it.id }
        val statuses = Friends.statuses(
            reading.filter { it.userId in ids && it.isStill(now) }.map { it.userId to it.asReading() },
            logs.filter { it.userId in ids }.map { it.userId to FriendStatus.Latest(it.book, it.percent, Days.instant(it.at)) },
            around.filterKeys { it in ids }.map { (id, at) -> id to Days.instant(at) },
        )
        return Moment(Friends.order(friends, statuses), statuses)
    }
}

/**
 * Where you and other readers stand, for every page, and the only thing that changes it. What you
 * tap shows at once: it's laid over what the database last said until fresh lists are in, and
 * taken away when it failed. When an answer gets lost, the lists are asked again before anything
 * is said.
 *
 * A change goes on when the page that asked for it goes away, and ends when you sign out.
 */
class FriendStore(
    private val backend: PeopleBackend,
    private val copies: SavedCopies,
    private val userId: String,
    internal val notes: Notes,
    private val counts: Counts = NoCounts,
    private val now: () -> Instant = Instant::now,
) : ViewModel() {
    /** What's kept on the phone. Who reads right now isn't: it would be a guess by the time it's read. */
    @Serializable
    private data class Known(
        val pairs: Friendships,
        val blocked: List<Person> = emptyList(),
        val suggested: List<SuggestedFriend> = emptyList(),
        val logs: List<FriendLog> = emptyList(),
        val around: Map<String, String> = emptyMap(),
    )

    private class Tap(val person: Person, val to: Standing)

    private var known: Known? = null
    private var reading = emptyList<ReadingNow>()
    private val taps = mutableListOf<Tap>()

    /** How many have been dealt with, for those who wait. */
    private val settled = MutableStateFlow(0)

    private val drawn = MutableStateFlow<FriendLists?>(null)

    /** Null until they're known. */
    val lists: StateFlow<FriendLists?> = drawn.asStateFlow()

    /** Who your friends are by the database, without a tap that's still being saved. */
    private val sure = MutableStateFlow(emptySet<String>())
    internal val saved: StateFlow<Set<String>> = sure.asStateFlow()

    private val couldnt = MutableStateFlow<Old?>(null)

    /** They couldn't be asked the last time, so they may be old. */
    val trouble: StateFlow<Old?> = couldnt.asStateFlow()

    /** One question at a time, so an older answer never comes in after a newer one. */
    private val turn = Mutex()
    private var loadedAt: Instant? = null
    private var heard: Instant? = null
    private var asking: Job? = null
    private var writing: Job? = null

    private val fromLastTime = viewModelScope.launch {
        copies.read(userId, COPY, Known.serializer())?.let { if (known == null) keep(it) }
    }

    /** Not again when it was just asked, unless [force]. What can't be asked stays as it was. */
    suspend fun load(force: Boolean = false) = viewModelScope.launch {
        fromLastTime.join()
        turn.withLock {
            val last = loadedAt
            if (force || last == null || Duration.between(last, now()) >= GAP) ask()
        }
    }.join()

    /** False when your friends can't be asked. The rest may fail alone. */
    private suspend fun ask(): Boolean {
        val fresh = try {
            coroutineScope {
                val blocked = orNull { backend.blockedPeople() }
                val suggested = orNull { backend.suggestedFriends() }
                val pairs = backend.friendships()
                val before = known ?: Known(pairs)
                before.copy(pairs = pairs, blocked = blocked.await() ?: before.blocked, suggested = suggested.await() ?: before.suggested)
            }
        } catch (e: BackendError) {
            couldnt.value = if (e.isOffline) Old.Offline else Old.Failed
            return false
        }
        loadedAt = now()
        couldnt.value = null
        keep(fresh)
        askWhatTheyreUpTo(fresh.pairs.friends.map { it.person.id })
        return true
    }

    /** What friends logged last, asked for [at] that time (Ticks). [rows] is null when that failed, and [lost] says how. */
    internal class Logs(val rows: List<FriendLog>?, val at: Long, val lost: Old?)

    private var logged: Logs? = null

    /** By the last question, once its answer is in. Null when there never was one. */
    internal suspend fun logs(): Logs? {
        do {
            val job = asking
            job?.join()
        } while (job !== asking)
        return logged
    }

    private fun askWhatTheyreUpTo(ids: List<String>) {
        asking?.cancel()
        asking = viewModelScope.launch {
            val open = orNull { backend.readingNow(ids) }
            val at = Ticks.next()
            val logs = async {
                try {
                    backend.friendLogs(ids).also { logged = Logs(it, at, null) }
                } catch (e: BackendError) {
                    logged = Logs(null, at, if (e.isOffline) Old.Offline else Old.Failed)
                    null
                }
            }
            val around = orNull { backend.lastActive(ids) }
            reading = open.await().orEmpty()
            val now = known ?: return@launch
            keep(now.copy(logs = logs.await() ?: now.logs, around = around.await() ?: now.around))
        }
    }

    private fun <T : Any> CoroutineScope.orNull(ask: suspend () -> T): Deferred<T?> = async {
        try {
            ask()
        } catch (_: BackendError) {
            null
        }
    }

    fun standing(personId: String): Standing = taps.lastOrNull { it.person.id == personId }?.to ?: known?.standing(personId) ?: Standing.Unknown

    private fun Known.standing(personId: String): Standing {
        fun List<Friendship>.of() = find { it.person.id == personId }?.id
        return when {
            blocked.any { it.id == personId } -> Standing.Blocked
            else -> pairs.friends.of()?.let(Standing::Friend) ?: pairs.incoming.of()?.let(Standing::AsksYou) ?: pairs.outgoing.of()?.let { Standing.Asked(it.ifEmpty { null }) } ?: Standing.None
        }
    }

    /** You're in the app, for those who may see when you were last around. Not again for a while. */
    suspend fun here() {
        val at = now()
        if (heard?.let { Duration.between(it, at) < HERE } == true) return
        heard = at
        try {
            backend.active()
        } catch (_: BackendError) {
            heard = null
        }
    }

    // Changes

    /** Asks them, or accepts when they asked you. */
    suspend fun add(person: Person): Outcome = when (known?.standing(person.id)) {
        is Standing.AsksYou -> accept(person)
        is Standing.Friend, is Standing.Asked -> busyOrDone(person)
        else -> change(person, Standing.Asked(null), done = { it is Standing.Asked || it is Standing.Friend }) {
            if (backend.addFriend(person.id)) counts.count(Signal.FriendRequested)
        }
    }

    suspend fun accept(person: Person): Outcome {
        val id = (known?.standing(person.id) as? Standing.AsksYou)?.id ?: return busyOrDone(person)
        return change(person, Standing.Friend(id), done = { it is Standing.Friend }) { backend.acceptFriend(id) }
    }

    /** Ends a friendship, takes back your request, or turns down theirs. They aren't told. */
    suspend fun end(person: Person): Outcome = afterwards(person) {
        // It was taken, but its id never came.
        if (known?.standing(person.id) == Standing.Asked(null) && !refreshed()) {
            return@afterwards Outcome.Failed(if (couldnt.value == Old.Offline) BookActions.OFFLINE else BookActions.DIDNT_SAVE)
        }
        val id = when (val stands = known?.standing(person.id)) {
            is Standing.Friend -> stands.id
            is Standing.AsksYou -> stands.id
            is Standing.Asked -> stands.id
            else -> null
        } ?: return@afterwards Outcome.Saved
        change(person, Standing.None, done = { it == Standing.None }) { backend.endFriendship(id) }
    }

    /** Neither sees the other from then on. They aren't told. */
    suspend fun block(person: Person): Outcome = afterwards(person) {
        change(person, Standing.Blocked, done = { it == Standing.Blocked }) { backend.block(person.id) }.also { if (it == Outcome.Saved) copies.remove(userId, pageOf(person.username)) }
    }

    suspend fun unblock(person: Person): Outcome = change(person, Standing.None, done = { it != Standing.Blocked }) { backend.unblock(person.id) }

    /** Once what's still being saved of them is. You said yes to this, so it's never dropped. */
    private suspend fun afterwards(person: Person, work: suspend () -> Outcome): Outcome = viewModelScope.outlasting(notes) {
        while (taps.any { it.person.id == person.id }) settled.first { taps.none { tap -> tap.person.id == person.id } }
        work()
    }

    /** What was begun on somebody's page goes on when that page goes away, as what's done here does. */
    internal suspend fun outlasting(work: suspend () -> Outcome): Outcome = viewModelScope.outlasting(notes, work)

    private fun busyOrDone(person: Person): Outcome = if (taps.any { it.person.id == person.id }) Outcome.Busy else Outcome.Saved

    /** [done]: whether it's so already, by what the database says after an answer got lost. */
    private suspend fun change(person: Person, to: Standing, done: (Standing) -> Boolean, work: suspend () -> Unit): Outcome {
        if (taps.any { it.person.id == person.id }) return Outcome.Busy
        val tap = Tap(person, to)
        taps += tap
        draw()
        return viewModelScope.outlasting(notes) {
            try {
                work()
                // Without fresh lists it stands as it was tapped.
                if (!refreshed()) known?.let { keep(it.with(tap)) }
                Outcome.Saved
            } catch (e: BackendError) {
                val asked = (e.isUnsure || e.code == BackendError.GONE) && refreshed()
                if (asked && known?.standing(person.id)?.let(done) == true) Outcome.Saved else Outcome.Failed(words(e, person))
            } finally {
                taps -= tap
                draw()
                settled.value++
            }
        }
    }

    private suspend fun refreshed(): Boolean = turn.withLock { ask() }

    private fun words(e: BackendError, person: Person) = when {
        e.isOffline -> BookActions.OFFLINE
        // They took it back, or they blocked you. Which of the two isn't for you to know.
        e.code == BackendError.GONE -> "That request isn't there anymore."
        e.code == REFUSED -> "${Words.firstName(person.displayName)} isn't taking friend requests right now."
        else -> BookActions.DIDNT_SAVE
    }

    // Showing

    private fun Known.with(tap: Tap): Known {
        fun List<Friendship>.but() = filter { it.person.id != tap.person.id }
        val others = Friendships(pairs.friends.but(), pairs.incoming.but(), pairs.outgoing.but())
        fun first(id: String, all: List<Friendship>) = listOf(Friendship(id, tap.person)) + all
        return copy(
            pairs = when (val to = tap.to) {
                is Standing.Friend -> others.copy(friends = first(to.id, others.friends))
                is Standing.Asked -> others.copy(outgoing = first(to.id.orEmpty(), others.outgoing))
                else -> others
            },
            blocked = (blocked - blocked.filter { it.id == tap.person.id }.toSet()).let { if (tap.to == Standing.Blocked) listOf(tap.person) + it else it },
        )
    }

    private fun Known.everybody() = (pairs.friends + pairs.incoming + pairs.outgoing).map { it.person.id } + blocked.map { it.id }

    private fun keep(fresh: Known) {
        known = fresh
        draw()
        sure.value = fresh.pairs.friends.mapTo(HashSet()) { it.person.id }
        writing?.cancel()
        writing = viewModelScope.launch { copies.write(userId, COPY, Known.serializer(), fresh) }
    }

    private fun draw() {
        val shown = taps.fold(known ?: return) { all, tap -> all.with(tap) }
        fun List<Friendship>.people() = map { it.person }
        val blocked = shown.blocked.mapTo(HashSet()) { it.id }
        drawn.value = FriendLists(
            shown.pairs.friends.people(), shown.pairs.incoming.people(), shown.pairs.outgoing.people(), shown.blocked, shown.suggested.filter { it.person.id !in blocked }, reading, shown.logs, shown.around,
            shown.everybody().associateWith { shown.standing(it) },
        )
    }

    companion object {
        private const val COPY = "friends"

        /** As on the iPhone and the website (src/domain/freshness.ts). */
        internal val GAP: Duration = Duration.ofSeconds(10)

        private val HERE: Duration = Duration.ofMinutes(5)

        /** The database's own rules say no. */
        private const val REFUSED = "42501"

        /** What the copy of somebody's page is kept under. */
        fun pageOf(username: String) = "person $username"
    }
}

/** Whether they still have it open. */
internal fun ReadingNow.isStill(now: Instant) = Friends.isReadingNow(Days.instant(updatedAt), fromLog, now)
internal fun ReadingNow.asReading() = FriendStatus.Reading(book, Days.instant(startedAt), if (fromLog) Days.instant(updatedAt) else null)
