package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubInvitation
import live.bookworms.app.data.ClubsBackend
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.usage.Counts
import live.bookworms.app.usage.NoCounts
import live.bookworms.rules.ClubVia
import live.bookworms.rules.ClubWords
import live.bookworms.rules.Signal

/** The clubs you're in, with what each is up to by its id, and those you were asked into. */
@Serializable
data class YourClubs(val clubs: List<MyClub>, val cards: Map<String, ClubCard> = emptyMap(), val invitations: List<ClubInvitation> = emptyList())

/** You aren't in a club anymore. [words] say so. */
class GoneClub(val id: String, val words: String)

/** What came of getting into a club. */
sealed interface Made {
    data class Club(val id: String) : Made

    /** [words] are for the reader. */
    data class Failed(val words: String) : Made

    /** The same is being done already, so this did nothing. */
    data object Busy : Made
}

/**
 * Your clubs, for every page, and the only thing that gets you into one, or out of it. When an answer gets lost,
 * the lists are asked again before anything is said. What was begun goes on when the page that
 * asked for it goes away, and ends when you sign out.
 */
class ClubStore(
    private val backend: Backend,
    private val copies: SavedCopies,
    private val userId: String,
    private val notes: Notes,
    private val counts: Counts = NoCounts,
    private val now: () -> Instant = Instant::now,
) : ViewModel() {
    private val known = MutableStateFlow<YourClubs?>(null)

    /** Null until they're known. */
    val lists: StateFlow<YourClubs?> = known.asStateFlow()

    private val couldnt = MutableStateFlow<Old?>(null)

    /** They, or what they're up to, couldn't be asked the last time, so that may be old. */
    val trouble: StateFlow<Old?> = couldnt.asStateFlow()

    private val left = Channel<GoneClub>(Channel.UNLIMITED)

    /** Each club you were in and aren't anymore, once. For one listener. */
    val gone: Flow<GoneClub> = left.receiveAsFlow()

    private val answers = MutableStateFlow<Map<String, Boolean>>(emptyMap())

    /** The invitations being answered, by their ids: whether that's a yes. */
    val answering: StateFlow<Map<String, Boolean>> = answers.asStateFlow()

    /** One question at a time, so an older answer never comes in after a newer one. */
    private val turn = Mutex()
    private var loadedAt: Instant? = null
    private var writing: Job? = null
    private var making = false

    private val fromLastTime = viewModelScope.launch {
        copies.read(userId, COPY, YourClubs.serializer())?.let { known.compareAndSet(null, it) }
    }

    /** Not again when they were just asked, unless [force]. What can't be asked stays as it was. */
    suspend fun load(force: Boolean = false) = viewModelScope.launch {
        fromLastTime.join()
        turn.withLock {
            val last = loadedAt
            if (force || last == null || Duration.between(last, now()) >= FriendStore.GAP) ask()
        }
    }.join()

    private suspend fun refreshed(): Boolean = turn.withLock { ask() }

    /** Whether you're its owner or an admin, as of now. Null when that can't be asked. */
    suspend fun runs(clubId: String): Boolean? = viewModelScope.async {
        fromLastTime.join()
        if (refreshed()) known.value?.clubs?.find { it.id == clubId }?.role?.isAdmin == true else null
    }.await()

    /** False when your clubs can't be asked. The rest may fail alone. */
    private suspend fun ask(): Boolean {
        var failed: BackendError? = null
        val before = known.value
        val at = Ticks.next()
        val fresh = try {
            coroutineScope {
                val cards = orNull({ backend.clubCards() }) { failed = it }
                val invitations = orNull({ backend.clubInvitations() })
                YourClubs(backend.myClubs(), cards.await() ?: before?.cards.orEmpty(), invitations.await() ?: before?.invitations.orEmpty())
            }
        } catch (e: BackendError) {
            couldnt.value = e.old
            return false
        }
        loadedAt = now()
        couldnt.value = failed?.old
        keep(fresh.copy(cards = fresh.cards.since(at)))
        for (club in before?.clubs.orEmpty().filter { was -> fresh.clubs.none { it.id == was.id } }) {
            out(club.id, leaving[club.id] ?: "You're not in ${club.name} anymore.")
        }
        return true
    }

    /** When you were in the discussions of clubs' books (Ticks). What was asked before that doesn't know of it. */
    private val visits = HashMap<String, Long>()

    /** You were in the discussion of a club's book, so nothing there is new. */
    fun seen(clubBookId: String) {
        visits[clubBookId] = Ticks.next()
        val yours = known.value ?: return
        if (yours.cards.values.any { it.clubBookId == clubBookId && it.newComments > 0 }) keep(yours.copy(cards = yours.cards.since(visits.getValue(clubBookId))))
    }

    /** These were asked for [at] that time, so without what you read after it. */
    private fun Map<String, ClubCard>.since(at: Long) = mapValues { (_, card) -> if ((visits[card.clubBookId] ?: 0) >= at) card.copy(newComments = 0) else card }

    private suspend fun out(clubId: String, words: String) {
        copies.remove(userId, pageOf(clubId))
        left.trySend(GoneClub(clubId, words))
    }

    private fun <T : Any> CoroutineScope.orNull(ask: suspend () -> T, failed: (BackendError) -> Unit = {}): Deferred<T?> = async {
        try {
            ask()
        } catch (e: BackendError) {
            failed(e)
            null
        }
    }

    private val BackendError.old get() = if (isOffline) Old.Offline else Old.Failed

    private fun keep(fresh: YourClubs) {
        known.value = fresh
        writing?.cancel()
        writing = viewModelScope.launch { copies.write(userId, COPY, YourClubs.serializer(), fresh) }
    }

    private fun isIn(clubId: String) = known.value?.clubs.orEmpty().any { it.id == clubId }

    // Getting into one

    /** A club whose answer never came: what it was to be called, and the clubs you had before it. */
    private class Unsure(val name: String, val had: Set<String>) {
        fun of(clubs: List<MyClub>) = clubs.find { it.name == name && it.id !in had }?.id
    }

    private var unsure: Unsure? = null

    /** Starts a club, which is yours then. */
    suspend fun create(name: String, description: String): Made = once {
        val called = name.trim()
        // What was to be made may be there. Without knowing what was there before, nobody could tell.
        if ((unsure != null || known.value == null) && !refreshed()) return@once Made.Failed(NOT_MADE.unlessOffline())
        val found = unsure?.of(known.value!!.clubs)
        val first = unsure?.name
        if (found != null && first != called) {
            unsure = null
            return@once Made.Failed("$first was created after all. Tap Create club again to start this one too.")
        }
        val made = found ?: run {
            val doubt = Unsure(called, known.value!!.clubs.mapTo(HashSet()) { it.id })
            unsure = doubt
            try {
                backend.createClub(called, description.trim().ifEmpty { null })
            } catch (e: BackendError) {
                val asked = !e.isUnsure || refreshed()
                doubt.takeIf { e.isUnsure && asked }?.of(known.value!!.clubs) ?: run {
                    if (asked) unsure = null
                    return@once Made.Failed(NOT_MADE.unlessOffline(e))
                }
            }
        }
        unsure = null
        cameIn(made, ClubVia.Created)
    }

    /** With an invite's [code], which opens the club with this id. */
    suspend fun join(code: String, clubId: String): Made = once {
        val into = try {
            backend.redeemInvite(code)
        } catch (e: BackendError) {
            when (e.wentIn(clubId)) {
                true -> clubId
                false -> return@once Made.Failed(NOT_JOINED.unlessOffline(e))
                null -> return@once Made.Failed(NOT_JOINED.unlessOffline())
            }
        }
        cameIn(into, ClubVia.InviteLink)
    }

    /**
     * Whether you're in after all. An invite that doesn't work anymore may be one that your own yes
     * used up, when the answer to it was lost. Null when that can't be asked.
     */
    private suspend fun BackendError.wentIn(clubId: String): Boolean? = when {
        !isUnsure && code != ClubsBackend.NO_SUCH_INVITE -> false
        refreshed() -> isIn(clubId)
        else -> null
    }

    private suspend fun cameIn(clubId: String, via: ClubVia): Made {
        counts.count(Signal.clubJoined(via))
        if (!isIn(clubId)) refreshed()
        return Made.Club(clubId)
    }

    private suspend fun once(work: suspend () -> Made): Made {
        if (making) return Made.Busy
        making = true
        var made: Made = Made.Busy
        viewModelScope.outlasting(notes) {
            try {
                made = work()
                (made as? Made.Failed)?.let { Outcome.Failed(it.words) } ?: Outcome.Saved
            } finally {
                making = false
            }
        }
        return made
    }

    private fun String.unlessOffline() = if (couldnt.value == Old.Offline) BookActions.OFFLINE else this

    // Getting out of one

    /** What's said of the clubs you're on your way out of, by their ids. */
    private val leaving = mutableMapOf<String, String>()

    suspend fun leave(club: Club): Outcome =
        goes(club, "You left ${club.name}.", "Couldn't leave the club. Try again.", "You can't leave the club. If you own it, hand it to someone else first.") { backend.takeOutOfClub(club.id, userId) }

    /** For everyone in it. */
    suspend fun delete(club: Club): Outcome =
        goes(club, "You deleted ${club.name}.", "Couldn't delete the club. Try again.", "Only the owner can delete the club.") { backend.deleteClub(club.id) }

    private suspend fun goes(club: Club, words: String, failed: String, refused: String, go: suspend () -> Unit): Outcome = viewModelScope.outlasting(notes) {
        leaving[club.id] = words
        try {
            try {
                go()
            } catch (e: BackendError) {
                // You may be out all the same.
                if (!refreshed() || isIn(club.id)) return@outlasting Outcome.Failed((if (e.code == ClubCareBackend.NOT_YOURS) refused else failed).unlessOffline(e))
            }
            // You're out, whether or not your clubs can be asked now.
            turn.withLock {
                val all = known.value
                if (all == null || isIn(club.id)) {
                    all?.let { keep(it.copy(clubs = it.clubs.filter { one -> one.id != club.id }, cards = it.cards - club.id)) }
                    out(club.id, words)
                }
            }
            Outcome.Saved
        } finally {
            leaving -= club.id
        }
    }

    // Invitations

    /** Yes or no to one. A no can be taken back from the note that says so. */
    suspend fun answer(invitation: ClubInvitation, accept: Boolean): Outcome {
        if (invitation.id in answers.value) return Outcome.Busy
        answers.update { it + (invitation.id to accept) }
        return viewModelScope.outlasting(notes) {
            try {
                try {
                    backend.answerInvitation(invitation.id, accept)
                } catch (e: BackendError) {
                    val closed = e.code == ClubsBackend.NO_SUCH_INVITE
                    if (!closed && (!e.isUnsure || waits(invitation) != false)) return@outlasting Outcome.Failed(BookActions.DIDNT_SAVE.unlessOffline(e))
                    if (accept) when (e.wentIn(invitation.clubId)) {
                        true -> {}
                        false -> return@outlasting gone(invitation)
                        null -> return@outlasting Outcome.Failed(BookActions.DIDNT_SAVE.unlessOffline())
                    } else if (closed) return@outlasting gone(invitation)
                }
                without(invitation)
                if (accept) {
                    cameIn(invitation.clubId, ClubVia.InAppInvite)
                } else {
                    notes.show(ClubWords.declined(invitation.club)) { viewModelScope.launch { (undo(invitation) as? Outcome.Failed)?.let { notes.show(it.words) } } }
                }
                Outcome.Saved
            } finally {
                answers.update { it - invitation.id }
            }
        }
    }

    /** It waits for your answer again. */
    private suspend fun undo(invitation: ClubInvitation): Outcome {
        try {
            backend.undoDecline(invitation.id)
        } catch (e: BackendError) {
            if (e.code == ClubsBackend.NO_SUCH_INVITE) return Outcome.Failed(ClubWords.INVITE_GONE)
            if (!e.isUnsure || waits(invitation) != true) return Outcome.Failed(BookActions.DIDNT_SAVE.unlessOffline(e))
        }
        known.value?.let { keep(it.copy(invitations = listOf(invitation) + it.invitations.filter { one -> one.id != invitation.id })) }
        return Outcome.Saved
    }

    /** Whether it still waits for an answer. Null when that can't be asked. */
    private suspend fun waits(invitation: ClubInvitation): Boolean? = try {
        backend.clubInvitations().any { it.id == invitation.id }
    } catch (_: BackendError) {
        null
    }

    private fun gone(invitation: ClubInvitation): Outcome {
        without(invitation)
        return Outcome.Failed(ClubWords.INVITE_GONE)
    }

    private fun without(invitation: ClubInvitation) = known.value?.let { keep(it.copy(invitations = it.invitations.filter { one -> one.id != invitation.id })) }

    companion object {
        private const val COPY = "clubs"
        private const val NOT_MADE = "Couldn't create the club. Try again."
        private const val NOT_JOINED = "Couldn't join with that invite. It may have just expired."

        /** What the copy of a club's page is kept under. */
        fun pageOf(clubId: String) = "club $clubId"
    }
}
