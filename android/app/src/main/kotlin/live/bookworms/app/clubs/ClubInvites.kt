package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubsBackend
import live.bookworms.app.data.InviteLink
import live.bookworms.app.data.InviteOption
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.PendingInvite
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.search.Looking
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubWords
import live.bookworms.rules.Friends
import live.bookworms.rules.InviteState
import live.bookworms.rules.Person
import live.bookworms.rules.SearchMatch

/** The club "Invite your club" is about: the smallest of those you run. */
fun smallestYouRun(clubs: List<MyClub>): MyClub? = clubs.filter { it.role.isAdmin }.minByOrNull { it.members }

/**
 * Who can be asked into a club. Without [words] the [options] are your friends, and null until
 * they're known. [pending] haven't answered yet, and [sending] are those whose invite is on its way,
 * or being taken back.
 */
data class Invitable(val words: String = "", val options: List<InviteOption>? = null, val are: Looking = Looking.Idle, val pending: List<PendingInvite> = emptyList(), val sending: Set<String> = emptySet())

/**
 * Asks people into a club you run, and looks after its links. When an answer gets lost, the
 * database is asked what it has before anything is said or done again. What was begun goes on when
 * the sheet closes. [lookAgain] asks whether you still run the club, after a no that may come from
 * that, and says null when it can't be asked.
 */
class ClubInvites(private val backend: ClubCareBackend, val clubId: String, val notes: Notes, private val lookAgain: suspend () -> Boolean? = { null }, private val now: () -> Instant = Instant::now) : ViewModel() {
    private var friends: List<InviteOption>? = null
    private var found: List<InviteOption> = emptyList()

    /** Null until it's known, and then "Invited" goes by it. */
    private var waiting: List<PendingInvite>? = null

    private val drawn = MutableStateFlow(Invitable())
    val people: StateFlow<Invitable> = drawn.asStateFlow()

    private val known = MutableStateFlow<List<InviteLink>?>(null)

    /** The newest first. Null until they're known. */
    val links: StateFlow<List<InviteLink>?> = known.asStateFlow()

    private val couldnt = MutableStateFlow<Old?>(null)

    /** Something of it couldn't be asked the last time. */
    val trouble: StateFlow<Old?> = couldnt.asStateFlow()

    /** One thing at a time, so an older answer never comes over what was done since. */
    private val turn = Mutex()
    private var looking: Job? = null

    /** What can't be asked stays as it was. */
    suspend fun load() = viewModelScope.launch { turn.withLock { ask() } }.join()

    private suspend fun ask() {
        var failed: Old? = null
        coroutineScope {
            fun <T : Any> CoroutineScope.orNull(ask: suspend () -> T): Deferred<T?> = async {
                try {
                    ask()
                } catch (e: BackendError) {
                    failed = if (e.isOffline) Old.Offline else Old.Failed
                    null
                }
            }
            val theirs = orNull { backend.inviteOptions(clubId) }
            val links = orNull { backend.inviteLinks(clubId) }
            val pending = orNull { backend.pendingInvites(clubId) }
            friends = theirs.await() ?: friends
            waiting = pending.await() ?: waiting
            draw()
            links.await()?.let { known.value = it }
        }
        couldnt.value = failed
    }

    private fun draw() = drawn.update {
        val ids = waiting?.mapTo(HashSet()) { one -> one.person.id }
        val options = if (it.isSearch) found else friends
        it.copy(pending = waiting.orEmpty(), options = if (ids == null) options else options?.map { one ->
            when {
                one.person.id in ids -> one.copy(state = InviteState.Invited)
                one.state == InviteState.Invited -> one.copy(state = InviteState.CanInvite)
                else -> one
            }
        })
    }

    private val Invitable.isSearch get() = words.length >= SearchMatch.MIN_QUERY

    // Looking for somebody

    /** [text] is in the box. */
    fun look(text: String) {
        val words = text.trim()
        if (words != drawn.value.words) find(words)
    }

    /** Once more, when it didn't work. */
    fun again() = find(drawn.value.words)

    /** A moment after you stop typing. Typing on calls it off, so an answer is always to the words that are there. */
    private fun find(words: String) {
        looking?.cancel()
        val fit = Friends.match(found.map { it.person }, words).mapTo(HashSet()) { it.id }
        found = found.filter { it.person.id in fit }
        drawn.update { it.copy(words = words, are = Looking.Idle) }
        if (drawn.value.isSearch) {
            drawn.update { it.copy(are = Looking.Loading) }
            looking = viewModelScope.launch {
                delay(250.milliseconds)
                val came = try {
                    found = backend.inviteOptions(clubId, words)
                    Looking.Done
                } catch (_: BackendError) {
                    found = emptyList()
                    Looking.Failed
                }
                drawn.update { it.copy(are = came) }
                draw()
            }
        }
        draw()
    }

    // Asking them

    suspend fun invite(person: Person): Outcome = with(person) {
        try {
            val id = backend.inviteToClub(clubId, person.id)
            waiting = listOf(PendingInvite(id, person)) + waiting.orEmpty().filter { it.person.id != person.id }
        } catch (e: BackendError) {
            // They may have joined or been asked by somebody else by now, too.
            if (e.isUnsure) askWaiting() else ask()
            if (!e.isUnsure || waiting.orEmpty().none { it.person.id == person.id }) {
                e.mayBeYou()
                return@with Outcome.Failed((if (e.isUnsure) ClubWords.inviteRefused(null) else ClubWords.inviteRefused(e.message)).unlessOffline(e))
            }
        }
        Outcome.Saved
    }

    /** Takes it back. */
    suspend fun cancel(invite: PendingInvite): Outcome = with(invite.person) {
        try {
            backend.cancelInvite(invite.id)
        } catch (e: BackendError) {
            if (e.code == ClubsBackend.NO_SUCH_INVITE) {
                ask()
                lookAgain()
                return@with Outcome.Failed(ClubWords.INVITE_GONE)
            }
            if (!e.isUnsure || !askWaiting() || waiting.orEmpty().any { it.id == invite.id }) return@with Outcome.Failed("Couldn't cancel that invite. Try again.".unlessOffline(e))
        }
        waiting = waiting?.filter { it.id != invite.id }
        Outcome.Saved
    }

    private suspend fun with(person: Person, work: suspend () -> Outcome): Outcome {
        if (person.id in drawn.value.sending) return Outcome.Busy
        drawn.update { it.copy(sending = it.sending + person.id) }
        return viewModelScope.outlasting(notes) {
            try {
                turn.withLock { work() }
            } finally {
                drawn.update { it.copy(sending = it.sending - person.id) }
                draw()
            }
        }
    }

    /** False when it can't be asked. */
    private suspend fun askWaiting(): Boolean = try {
        waiting = backend.pendingInvites(clubId)
        true
    } catch (_: BackendError) {
        false
    }

    private suspend fun BackendError.mayBeYou() {
        if (code == ClubCareBackend.NOT_YOURS) lookAgain()
    }

    // Links

    /** A link whose answer never came: what it was to be, and those there were before it. */
    private class Unsure(val role: ClubRole, val days: Int, val had: Set<String>) {
        fun isIn(links: List<InviteLink>) = links.any { it.role == role && it.id !in had }
    }

    private var unsure: Unsure? = null
    private var making = false

    /** A new link. */
    suspend fun make(role: ClubRole, days: Int): Outcome {
        if (making) return Outcome.Busy
        making = true
        return viewModelScope.outlasting(notes) {
            try {
                turn.withLock { create(role, days) }
            } finally {
                making = false
            }
        }
    }

    private suspend fun create(role: ClubRole, days: Int): Outcome {
        // What was to be made may be there. Without knowing what was there before, nobody could tell.
        if (unsure != null || known.value == null) askLinks()?.let { return Outcome.Failed(NOT_MADE.unlessOffline(it)) }
        val before = unsure
        unsure = null
        if (before != null && before.role == role && before.days == days && before.isIn(known.value.orEmpty())) return Outcome.Saved
        val doubt = Unsure(role, days, known.value.orEmpty().mapTo(HashSet()) { it.id })
        try {
            backend.makeInviteLink(clubId, role, now().plus(minOf(Duration.ofDays(days.toLong()), LONGEST)))
        } catch (e: BackendError) {
            if (e.isUnsure && askLinks() != null) {
                unsure = doubt
            } else if (e.isUnsure && doubt.isIn(known.value.orEmpty())) {
                return Outcome.Saved
            }
            e.mayBeYou()
            return Outcome.Failed((if (e.code == ClubCareBackend.NOT_YOURS) "You can't create that invite." else NOT_MADE).unlessOffline(e))
        }
        // It's there, but only its answer says what its code is.
        askLinks()?.let {
            unsure = doubt
            couldnt.value = if (it.isOffline) Old.Offline else Old.Failed
        }
        return Outcome.Saved
    }

    /** Nobody can join with it anymore. */
    suspend fun revoke(link: InviteLink): Outcome = viewModelScope.outlasting(notes) {
        turn.withLock {
            try {
                backend.revokeInviteLink(link.id)
            } catch (e: BackendError) {
                // Who doesn't run the club is shown no links at all, whatever still works.
                val runs = if (e.isUnsure || e.code == ClubCareBackend.NOT_YOURS) lookAgain() else null
                val gone = runs == true && askLinks() == null && known.value.orEmpty().none { it.id == link.id }
                if (!gone) return@withLock Outcome.Failed((if (runs == false && !e.isUnsure) "Only club admins can revoke a link." else "Couldn't revoke that link. Try again.").unlessOffline(e))
            }
            known.update { all -> all?.filter { it.id != link.id } }
            Outcome.Saved
        }
    }

    /** Why they can't be asked, or null when they were. */
    private suspend fun askLinks(): BackendError? = try {
        known.value = backend.inviteLinks(clubId)
        null
    } catch (e: BackendError) {
        e
    }

    private companion object {
        const val NOT_MADE = "Couldn't create that link. Try again."

        /** The database counts 90 days from its own clock, and this phone's may be ahead. */
        val LONGEST: Duration = Duration.ofDays(90).minusHours(1)
    }
}
