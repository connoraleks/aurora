package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlin.math.abs
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BuddyReadsBackend
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyRole
import live.bookworms.rules.BuddyWeek
import live.bookworms.rules.FriendNotes
import live.bookworms.rules.Person
import live.bookworms.rules.Words

/** Those you're in or asked into. Null until it's known, and maybe [old] when the last try to ask it failed. */
data class KnownBuddies(val reads: List<BuddyRead>? = null, val old: Old? = null)

/** One of them, or that it isn't open to you ([closed]). */
data class KnownBuddyRead(val read: BuddyRead? = null, val old: Old? = null, val closed: Boolean = false)

/**
 * The books you read together with friends, for every page that shows some of them, and the only thing
 * that changes them. How far everyone is, is the database's answer each time, so nothing of it is kept on
 * the phone and nothing shows before it's saved. When an answer gets lost the buddy read is looked at, and
 * what's so already is done.
 *
 * Each of your [moves] in a book may be one in theirs, so then they're asked for again. Whoever you block
 * is out of all of them from that moment on, by name too.
 */
class BuddyStore(private val backend: BuddyReadsBackend, friends: FriendStore, private val me: String, val notes: Notes, moves: Flow<Unit>, private val now: () -> Instant = Instant::now) : ViewModel() {
    private val said = MutableStateFlow(KnownBuddies())
    private val saidOf = MutableStateFlow(emptyMap<String, KnownBuddyRead>())
    private val blocked = friends.lists.filterNotNull().map { lists -> lists.blocked.mapTo(HashSet()) { it.id } }.onStart { emit(HashSet()) }

    val mine: StateFlow<KnownBuddies> = combine(said, blocked) { all, blocked -> all.copy(reads = all.reads?.mapNotNull { it.seen(blocked) }) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, KnownBuddies())

    /** Each that was asked about, by its id. */
    val opened: StateFlow<Map<String, KnownBuddyRead>> = combine(saidOf, blocked) { all, blocked ->
        all.mapValues { (_, one) -> if (one.read == null) one else one.read.seen(blocked)?.let { one.copy(read = it) } ?: KnownBuddyRead(closed = true) }
    }.stateIn(viewModelScope, SharingStarted.Eagerly, emptyMap())

    /** Null for an invitation that nobody you see stands behind. */
    private fun BuddyRead.seen(blocked: Set<String>): BuddyRead? {
        val left = members.filter { it.person.id !in blocked }
        val others = left.filter { it.joined && it.person.id != me }
        return if (!joined && others.isEmpty()) null else copy(members = left, invitedBy = invitedBy?.takeIf { name -> others.any { it.person.displayName == name } })
    }

    // One question at a time. What was saved is laid over the answers in turn, so an older one never undoes it.
    private val turn = Mutex()
    private var askedAt: Instant? = null

    init {
        viewModelScope.launch {
            moves.conflate().collect {
                askedAt = null
                val known = said.value.reads
                if (known?.isNotEmpty() == true) load(force = true)
                if (known == null) for ((id, one) in saidOf.value) if (one.read?.ended == false) open(id)
            }
        }
    }

    /** All of yours. Not again when they were just asked, unless [force]. What can't be asked stays as it was. */
    suspend fun load(force: Boolean = false) = viewModelScope.launch {
        turn.withLock { if (force || askedAt.let { it == null || Duration.between(it, now()) >= FriendStore.GAP }) ask() }
    }.join()

    private suspend fun ask(): BackendError? {
        askedAt = null
        val at = now()
        try {
            val all = backend.buddyReads()
            said.value = KnownBuddies(all)
            saidOf.update { known -> known + all.filter { it.id in known }.associate { it.id to KnownBuddyRead(it) } }
            askedAt = at
            return null
        } catch (e: BackendError) {
            said.update { it.copy(old = e.old()) }
            return e
        }
    }

    suspend fun open(id: String) = viewModelScope.launch {
        // What the lists have of it is there while the rest is asked.
        if (saidOf.value[id]?.read == null) said.value.reads?.find { it.id == id }?.let { known -> saidOf.update { it + (id to KnownBuddyRead(known)) } }
        turn.withLock { ask(id) }
    }.join()

    private suspend fun ask(id: String): Boolean = try {
        place(id, backend.buddyRead(id))
        true
    } catch (e: BackendError) {
        saidOf.update { it + (id to (it[id] ?: KnownBuddyRead()).copy(old = e.old())) }
        false
    }

    /** What's so of one, in the lists too. Null when it isn't open to you. */
    private fun place(id: String, read: BuddyRead?) {
        saidOf.update { it + (id to KnownBuddyRead(read, closed = read == null)) }
        said.update { all ->
            all.copy(reads = all.reads?.let { reads ->
                when {
                    read == null || read.ended -> reads.filter { it.id != id }
                    reads.any { it.id == id } -> reads.map { if (it.id == id) read else it }
                    else -> listOf(read) + reads
                }.sortedBy { it.joined }
            })
        }
    }

    private fun known(id: String): BuddyRead? = saidOf.value[id]?.read ?: said.value.reads?.find { it.id == id }

    private fun BackendError.old() = if (isOffline) Old.Offline else Old.Failed
    private fun BackendError.why() = forReader ?: FriendNotes.says("").unlessOffline(this)

    // Starting

    private data class Ask(val friends: Set<String>, val starts: String?, val ends: String?)

    /** One whose answer got lost, and those there were before it. */
    private class Unheard(val ask: Ask, val before: Set<String>)

    private val unheard = HashMap<String, Unheard>()
    private var starting = false

    /** Asks these [friends] to read a book with you, who are told. [started] gets its id once it's there. */
    suspend fun start(bookId: String, friends: List<String>, starts: String?, ends: String?, started: (String) -> Unit): Outcome {
        if (starting) return Outcome.Busy
        starting = true
        return viewModelScope.outlasting(notes) {
            try {
                begin(bookId, friends, Ask(friends.toSet(), starts, ends), started)
            } finally {
                starting = false
            }
        }
    }

    private suspend fun begin(bookId: String, friends: List<String>, ask: Ask, started: (String) -> Unit): Outcome {
        fun begunSince(before: Set<String>) = said.value.reads?.find { it.id !in before && it.book.id == bookId && it.joined && it.role == BuddyRole.Host }
        // One whose answer gets lost can only be told from those before it.
        turn.withLock { ask() }?.let { return Outcome.Failed(it.why()) }
        unheard.remove(bookId)?.let { earlier ->
            begunSince(earlier.before)?.let {
                if (earlier.ask != ask) notes.show("That buddy read had already started. You can change it here.")
                started(it.id)
                return Outcome.Saved
            }
        }
        val before = said.value.reads.orEmpty().mapTo(HashSet()) { it.id }
        val id = try {
            backend.startBuddyRead(bookId, friends, ask.starts, ask.ends)
        } catch (e: BackendError) {
            val found = if (e.isUnsure && turn.withLock { ask() } == null) begunSince(before) else null
            if (found == null) {
                // It may still be on its way, so the next try looks once more.
                if (e.isUnsure) unheard[bookId] = Unheard(ask, before)
                return Outcome.Failed(e.why())
            }
            found.id
        }
        if (known(id) == null) turn.withLock { ask(id) }
        started(id)
        return Outcome.Saved
    }

    // Changing one

    suspend fun answer(id: String, join: Boolean): Outcome = change(
        id, { if (join) it?.joined == true && !it.ended else it == null || it.ended },
        { read -> if (join) read.copy(joined = true, invitedBy = null, members = read.members.map { if (it.person.id == me) it.copy(joined = true) else it }) else null },
    ) { backend.answerBuddyRead(id, join) }

    suspend fun leave(id: String): Outcome = change(id, { it == null }, { null }) { backend.leaveBuddyRead(id) }

    /** All of it at once: what isn't given is cleared. */
    suspend fun schedule(id: String, starts: String?, ends: String?, weeks: List<BuddyWeek>): Outcome {
        val tidy = weeks.map { it.copy(label = it.label.trim()) }
        fun BuddyRead.hasThem() = this.starts == starts && this.ends == ends && this.weeks.size == tidy.size && this.weeks.zip(tidy).all { (has, wants) -> has.copy(toPercent = wants.toPercent) == wants && abs(has.toPercent - wants.toPercent) < 0.01 }
        return change(id, { it?.hasThem() == true }, { it.copy(starts = starts, ends = ends, weeks = tidy) }) { backend.setBuddySchedule(id, starts, ends, tidy) }
    }

    suspend fun cohost(id: String, userId: String, on: Boolean): Outcome {
        val role = if (on) BuddyRole.CoHost else BuddyRole.Reader
        return change(
            id, { read -> read?.members?.any { it.person.id == userId && it.role == role } == true },
            { read -> read.copy(members = read.members.map { if (it.person.id == userId) it.copy(role = role) else it }) },
        ) { backend.setBuddyCohost(id, userId, on) }
    }

    /** Takes them out, or their invitation back. They can't be asked into it again. */
    suspend fun remove(id: String, userId: String): Outcome = change(
        id, { read -> read != null && read.members.none { it.person.id == userId } },
        { read -> read.copy(members = read.members.filter { it.person.id != userId }) },
    ) { backend.removeFromBuddyRead(id, userId) }

    /** Asks them in. Who was taken out stays out without the database saying so, and that's told here. */
    suspend fun invite(id: String, people: List<Person>): Outcome = one(id) {
        var refused: BackendError? = null
        try {
            backend.inviteToBuddyRead(id, people.map { it.id })
        } catch (e: BackendError) {
            refused = e
        }
        val asked = turn.withLock { ask(id) }
        val out = if (asked) people.filter { one -> known(id)?.members?.none { it.person.id == one.id } != false } else emptyList()
        if (refused != null && (!asked || out.isNotEmpty())) return@one Outcome.Failed(refused.why())
        val told = "Invited ${Words.counted(people.size - out.size, "friend")}."
        if (out.isEmpty()) {
            notes.show(told)
            return@one Outcome.Saved
        }
        Outcome.Failed(listOfNotNull(told.takeIf { out.size < people.size }, "${Words.listed(out.map { it.displayName })} can't be invited to this one.").joinToString(" "))
    }

    private val busy = mutableSetOf<String>()

    /** One change at a time to each. */
    private suspend fun one(id: String, work: suspend () -> Outcome): Outcome {
        if (!busy.add(id)) return Outcome.Busy
        return viewModelScope.outlasting(notes) {
            try {
                work()
            } finally {
                busy -= id
            }
        }
    }

    /** It [becomes] that also when nothing can be asked after it. After a no it's done when it [isSo] already. */
    private suspend fun change(id: String, isSo: (BuddyRead?) -> Boolean, becomes: (BuddyRead) -> BuddyRead?, work: suspend () -> Unit): Outcome = one(id) {
        try {
            work()
        } catch (e: BackendError) {
            return@one if (turn.withLock { ask(id) } && isSo(saidOf.value[id]?.read)) Outcome.Saved else Outcome.Failed(e.why())
        }
        turn.withLock {
            val known = known(id)
            val read = known?.let(becomes)
            if (known != null) place(id, read)
            if (known == null || read != null) ask(id)
        }
        Outcome.Saved
    }
}
