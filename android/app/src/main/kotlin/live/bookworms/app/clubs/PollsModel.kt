package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Instant
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.Poll
import live.bookworms.app.data.PollVote
import live.bookworms.app.data.PollsBackend
import live.bookworms.app.friends.FriendLists
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Tapped
import live.bookworms.app.friends.Taps
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline

/** A club's [polls] with your votes as you tapped them, the latest first. Null until they're known. [old] when the last try to ask failed. */
data class KnownPolls(val polls: List<Poll>? = null, val old: Old? = null)

/**
 * What a club asks itself. A vote shows at once and goes back when it didn't save. Whoever you blocked
 * isn't in it from that moment on. The club is told of a poll, so one is started only once, also when
 * the answer gets lost.
 */
class PollsModel(
    private val backend: Backend, private val club: ClubModel, private val friends: FriendStore, private val clubId: String, private val me: String, val notes: Notes, val now: () -> Instant = Instant::now,
) : ViewModel() {
    /** What the database said, asked for [at] that time (Ticks). */
    private data class Said(val polls: List<Poll>? = null, val at: Long = 0, val old: Old? = null)

    /** Where a vote goes: the poll when you pick one, and otherwise one of its options. */
    private data class Ballot(val pollId: String, val optionId: String?)

    private val said = MutableStateFlow(Said())

    /** What's picked there, or null when nothing is. */
    private val laid = MutableStateFlow(emptyMap<Ballot, Tapped<String?>>())

    val page: StateFlow<KnownPolls> = combine(said, laid, friends.lists, club.page.map { it.gone }, ::together).stateIn(viewModelScope, SharingStarted.Eagerly, KnownPolls())

    /** What's known right now. The [page] hears of it a moment later. */
    private val known get() = together(said.value, laid.value, friends.lists.value, club.page.value.gone)

    private fun together(said: Said, laid: Map<Ballot, Tapped<String?>>, lists: FriendLists?, gone: Boolean): KnownPolls {
        // What a club says to who isn't in it.
        if (gone) return KnownPolls()
        val blocked = lists?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        return KnownPolls(said.with(laid)?.filter { it.byId !in blocked }?.map { poll -> if (poll.votes.none { it.userId in blocked }) poll else poll.copy(votes = poll.votes.filter { it.userId !in blocked }) }, said.old)
    }

    /** With the votes it doesn't know of yet. */
    private fun Said.with(laid: Map<Ballot, Tapped<String?>>): List<Poll>? {
        val newer = laid.entries.filter { it.value.isNewerThan(at) }
        return polls?.map { poll -> newer.filter { it.key.pollId == poll.id }.fold(poll) { one, (where, pick) -> one.with(where, pick.to) } }
    }

    /** With your vote there, and not where it was before. */
    private fun Poll.with(where: Ballot, pick: String?) = copy(votes = votes.filter { it.userId != me || (where.optionId != null && it.optionId != where.optionId) } + listOfNotNull(pick?.let { PollVote(it, me) }))

    init {
        viewModelScope.launch {
            club.page.map { it.gone }.distinctUntilChanged().collect { if (it) said.value = Said() }
        }
    }

    /** Each time the page comes up. */
    suspend fun load() = viewModelScope.launch {
        launch { club.load() }
        ask()
    }.join()

    /** Null when they couldn't be asked. */
    private suspend fun ask(): List<Poll>? {
        val at = Ticks.next()
        return try {
            backend.polls(clubId).also { polls -> said.update { if (at < it.at) it else Said(polls, at) } }
        } catch (e: BackendError) {
            said.update { it.copy(old = if (e.isOffline) Old.Offline else Old.Failed) }
            null
        }
    }

    // Votes

    private val taps = Taps<Ballot, String?>(viewModelScope, notes, "Couldn't save your vote. Try again.", { where, what -> laid.update { if (what == null) it - where else it + (where to what) } }) { where, pick ->
        try {
            if (where.optionId == null) backend.pickOne(where.pollId, pick) else backend.pickAny(where.optionId, pick != null)
        } catch (e: BackendError) {
            if (e.code != ClubCareBackend.NOT_YOURS && e.code != PollsBackend.NO_SUCH_OPTION) throw e
            club.load()
            val poll = (ask() ?: throw e).find { it.id == where.pollId }
            when {
                // It says so itself.
                club.page.value.gone -> {}
                poll == null -> throw BackendError(e.status, e.code, "It's gone", forReader = DELETED)
                !poll.isOpen(now()) -> throw BackendError(e.status, e.code, "It's closed", forReader = "This poll is closed.")
                // Another phone was there first.
                poll.with(where, pick).picksOf(me) != poll.picksOf(me) -> throw e
            }
        }
    }

    /** Picks that option, or takes it back when it's yours already. */
    fun vote(pollId: String, optionId: String) {
        val poll = known.polls?.find { it.id == pollId }?.takeIf { it.isOpen(now()) } ?: return
        taps.tap(Ballot(pollId, optionId.takeIf { poll.many }), optionId.takeIf { it !in poll.picksOf(me) })
    }

    // Starting one

    private data class Asked(val question: String, val options: List<String>, val many: Boolean)

    /** One that's perhaps there: nobody could say. [known] were before it. */
    private data class Unsure(val form: String, val asked: Asked, val known: Set<String>)

    private var unsure: Unsure? = null
    private var busy = false

    /** Blank [options] don't count. Trying again from the same [form] never leaves two, whatever was changed in between. */
    suspend fun create(form: String, question: String, options: List<String>, many: Boolean): Outcome = one { create(form, Asked(question.trim(), options.map { it.trim() }.filter { it.isNotEmpty() }, many)) }

    private suspend fun create(form: String, asked: Asked): Outcome {
        unsure?.takeIf { it.form == form }?.let { first ->
            val made = (ask() ?: return Outcome.Failed(BookActions.OFFLINE)).find { it.isIt(first) }
            unsure = null
            if (made != null && first.asked == asked) return Outcome.Saved
            // A question can't be changed. One that somebody answered stays.
            if (made != null && made.votes.isEmpty()) try {
                backend.deletePoll(made.id)
            } catch (e: BackendError) {
                unsure = first
                return Outcome.Failed(NOT_CREATED.unlessOffline(e))
            }
        }
        val it = Unsure(form, asked, said.value.polls.orEmpty().mapTo(HashSet()) { it.id })
        try {
            backend.createPoll(clubId, asked.question, asked.options, asked.many)
        } catch (e: BackendError) {
            val all = if (e.isUnsure) ask() else emptyList()
            if (all == null) unsure = it
            if (all.orEmpty().none { poll -> poll.isIt(it) }) {
                club.load()
                return Outcome.Failed((if (e.code == ClubCareBackend.NOT_YOURS) "Only members can start a poll." else NOT_CREATED).unlessOffline(e))
            }
        }
        ask()
        return Outcome.Saved
    }

    private fun Poll.isIt(made: Unsure) = byId == me && id !in made.known && Asked(question, options.map { it.label }, many) == made.asked

    // Closing and deleting

    /** It takes no more votes. */
    suspend fun close(id: String): Outcome = one { settle(id, "Couldn't close the poll. Try again.", { it?.closedAt != null }, { it.copy(closedAt = "${now()}") }) { backend.closePoll(id) } }

    /** Everybody's votes go with it. */
    suspend fun delete(id: String): Outcome = one { settle(id, "Couldn't delete the poll. Try again.", { it == null }, { null }) { backend.deletePoll(id) } }

    /** Changes one that's there. It [becomes] that also when nothing can be asked after it. [done]: whether it's so, whatever was answered. */
    private suspend fun settle(id: String, failed: String, done: (Poll?) -> Boolean, becomes: (Poll) -> Poll?, save: suspend () -> Unit): Outcome {
        try {
            save()
        } catch (e: BackendError) {
            val all = ask()
            val poll = all?.find { it.id == id }
            if (all == null || !done(poll)) {
                club.load()
                return Outcome.Failed(when {
                    all != null && poll == null -> DELETED
                    e.code == ClubCareBackend.NOT_YOURS -> "Only who started it and the club's admins can do that."
                    else -> failed.unlessOffline(e)
                })
            }
        }
        said.update { it.copy(polls = it.with(laid.value.filterValues { vote -> vote.at != Long.MAX_VALUE })?.mapNotNull { poll -> if (poll.id == id) becomes(poll) else poll }, at = Ticks.next()) }
        ask()
        return Outcome.Saved
    }

    private suspend fun one(work: suspend () -> Outcome): Outcome {
        if (busy) return Outcome.Busy
        busy = true
        return viewModelScope.outlasting(notes) {
            try {
                work()
            } finally {
                busy = false
            }
        }
    }

    private companion object {
        const val DELETED = "That poll was deleted."
        const val NOT_CREATED = "Couldn't create the poll. Try again."
    }
}
