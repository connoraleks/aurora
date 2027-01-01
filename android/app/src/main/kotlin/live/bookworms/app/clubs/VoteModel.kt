package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.Nomination
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.data.RoundsBackend
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.VoteRound
import live.bookworms.app.data.Wish
import live.bookworms.app.friends.FriendLists
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.BookVote
import live.bookworms.rules.VoteStatus

/**
 * A club's vote: the [open] round, the [last] one that ended, and what of its [wishes] could go into the
 * next. [here] is who's in the club and not blocked, and [lists] are the wishlists they brought. [order] is your ballot as it shows, [unsent] when the database doesn't have it like that. It's
 * [known] once the database said so. [old] when the last try to ask failed.
 */
data class KnownVote(
    val open: RoundDetail? = null, val last: RoundDetail? = null, val wishes: List<Wish> = emptyList(), val known: Boolean = false, val old: Old? = null,
    val order: List<String> = emptyList(), val unsent: Boolean = false, val here: List<ClubMember> = emptyList(), val lists: List<BroughtList> = emptyList(),
    /** How many could vote: whoever you blocked as well, as the count has theirs. */
    val everyone: Int = 0,
)

/** The order of somebody who hasn't sent it. A club has one round open at a time, so there's one for each club. */
@Serializable
private data class KeptOrder(val roundId: String, val order: List<String>)

/**
 * How a club picks its next book. Each step is taken once: another admin may take it at the same time,
 * and that's as good. The order of your books stays on this phone until you send it.
 */
class VoteModel(
    private val backend: Backend, private val club: ClubModel, private val friends: FriendStore, private val copies: SavedCopies, private val clubId: String, private val me: String, val notes: Notes,
) : ViewModel() {
    /** What the database said, asked for [at] that time (Ticks). */
    private data class Said(val open: RoundDetail? = null, val last: RoundDetail? = null, val wishes: List<Wish> = emptyList(), val lists: List<BroughtList> = emptyList(), val at: Long = 0, val old: Old? = null) {
        fun round(id: String) = listOfNotNull(open, last).find { it.round.id == id }

        /** With the open round as [change] leaves it. */
        fun with(id: String, change: (RoundDetail) -> RoundDetail?) = if (open?.round?.id == id) copy(open = change(open)) else this
    }

    private val said = MutableStateFlow(Said())
    private val kept = MutableStateFlow<KeptOrder?>(null)
    private val copy = "ballot-$clubId"

    val page: StateFlow<KnownVote> = combine(said, kept, friends.lists, club.page, ::together).stateIn(viewModelScope, SharingStarted.Eagerly, KnownVote())

    private fun together(said: Said, kept: KeptOrder?, lists: FriendLists?, club: KnownClub): KnownVote {
        // What a club says to who isn't in it.
        if (club.gone) return KnownVote()
        val blocked = lists?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        val here = club.club?.members.orEmpty().filter { it.userId !in blocked }
        val ids = here.mapTo(HashSet()) { it.userId }
        val books = said.open?.nominations.orEmpty().map { it.id }
        val sent = BookVote.ballotOrder(null, said.open?.ballot.orEmpty(), books)
        val order = BookVote.ballotOrder(kept?.takeIf { it.roundId == said.open?.round?.id }?.order, sent, books)
        return KnownVote(said.open?.without(blocked), said.last?.without(blocked), said.wishes.sharedBy(ids, least = 1), said.at > 0, said.old, order, order != sent, here, said.lists.filter { it.userId in ids }, club.club?.members.orEmpty().size)
    }

    /** The books stay. Nobody reads who put one in and why, if it's somebody you blocked or the database doesn't name. */
    private fun RoundDetail.without(blocked: Set<String>) = copy(nominations = nominations.map {
        if (it.club || it.byId == null || (it.by != null && it.byId !in blocked)) it else it.copy(by = null, pitch = null)
    })

    init {
        viewModelScope.launch {
            club.page.map { it.gone }.distinctUntilChanged().collect { gone ->
                if (!gone) return@collect
                said.value = Said()
                keep(null)
            }
        }
    }

    private var opened = false

    /** Each time the page comes up. */
    suspend fun load() = viewModelScope.launch {
        launch { club.load() }
        look()
    }.join()

    /** The same for a page that asks for the club itself. */
    suspend fun look() = viewModelScope.launch {
        if (!opened) kept.value = copies.read(me, copy, KeptOrder.serializer())
        opened = true
        ask()
    }.join()

    /** Null when it couldn't be asked. */
    private suspend fun ask(): Said? {
        val at = Ticks.next()
        return try {
            coroutineScope {
                val rounds = backend.rounds(clubId)
                val open = rounds.find { it.status != VoteStatus.Closed }
                val books = async { open?.let { backend.roundDetail(it) } }
                val last = async { rounds.find { it.status == VoteStatus.Closed }?.let { backend.roundDetail(it) } }
                // Nobody can add any while you vote.
                val (wishes, lists) = if (open?.status == VoteStatus.Voting) emptyList<Wish>() to emptyList() else {
                    val lists = async { beside(said.value.lists) { backend.broughtLists(clubId) } }
                    beside(said.value.wishes) { backend.voteBooks(clubId) } to lists.await()
                }
                Said(books.await(), last.await(), wishes, lists, at)
            }.also { answer ->
                said.update { if (at < it.at) it else answer }
                kept.value?.let { arrange(it.roundId, it.order) }
            }
        } catch (e: BackendError) {
            said.update { it.copy(old = if (e.isOffline) Old.Offline else Old.Failed) }
            null
        }
    }

    /** What the round can do without stays as it was [before]. */
    private suspend fun <T> beside(before: T, ask: suspend () -> T): T = try {
        ask()
    } catch (_: BackendError) {
        before
    }

    // Your order

    /** The books in the order you put them in, your favorite first. It isn't sent by that. */
    fun arrange(order: List<String>) {
        arrange(said.value.open?.round?.id ?: return, order)
    }

    /** Kept only while it's of the open round, and not what you sent. */
    private fun arrange(roundId: String, order: List<String>) {
        val open = said.value.open
        keep(KeptOrder(roundId, order).takeIf { open?.round?.id == roundId && order != BookVote.ballotOrder(null, open.ballot, open.nominations.map { it.id }) })
    }

    /** Back to the one you sent. */
    fun dropOrder() = keep(null)

    private fun keep(it: KeptOrder?) {
        if (it == kept.value) return
        kept.value = it
        viewModelScope.launch { if (it == null) copies.remove(me, copy) else copies.write(me, copy, KeptOrder.serializer(), it) }
    }

    /** Your vote, in place of the one you sent before. */
    suspend fun cast(order: List<String>): Outcome {
        val roundId = said.value.open?.round?.id ?: return Outcome.Failed(ROUND_CANCELED)
        return one {
            settle(
                roundId, { it.round(roundId)?.ballot == order }, { it.with(roundId) { its -> its.copy(ballot = order, votesIn = its.votesIn + if (its.ballot.isEmpty()) 1 else 0) } }, { BookVote.ballotError(it.code) },
            ) { backend.castBallot(roundId, order) }.also { if (it == Outcome.Saved) keep(null) }
        }
    }

    // Its books

    /** [pitch]: why this one. */
    suspend fun nominate(roundId: String, bookId: String, pitch: String?): Outcome = one {
        fun Said.mine() = round(roundId)?.has(bookId, me) == true
        // One of yours that nobody knew of is the one whose answer got lost.
        val before = said.value.mine()
        settle(roundId, { !before && it.mine() }, { it }, { e, now -> notNominated(e, now?.round(roundId)?.round?.status) }) { backend.nominate(roundId, bookId, pitch?.trim()?.ifEmpty { null }) }
    }

    suspend fun withdraw(nominationId: String): Outcome = one {
        fun Said.has() = open?.nominations?.any { it.id == nominationId } == true
        settle(null, { !it.has() }, { said -> said.copy(open = said.open?.let { its -> its.copy(nominations = its.nominations.filter { it.id != nominationId }) }) }, { "Couldn't take that book out. Try again." }) { backend.withdraw(nominationId) }
    }

    // Its steps

    /** One that perhaps started: nobody could say. */
    private var unsure = false

    /** Takes nominations, with these [books] from the wishlists in it. The database names one without a [title]. */
    suspend fun start(title: String, each: Int, books: List<String>): Outcome = one {
        try {
            backend.startRound(clubId, title.trim(), each, books)
        } catch (e: BackendError) {
            val now = ask()
            val mine = e.isUnsure || unsure
            unsure = now == null && mine
            if (now?.open == null || !mine) return@one refused(e, when (e.code) {
                RoundsBackend.THERE_ALREADY -> "Finish the open round first."
                ClubCareBackend.NOT_YOURS -> "Only club admins can start a round."
                else -> "Couldn't start the round. Try again."
            })
            return@one Outcome.Saved
        }
        unsure = false
        ask()
        Outcome.Saved
    }

    /** To the step after the one that [round] shows, and no further. */
    suspend fun advance(round: VoteRound): Outcome = one {
        val opens = round.status == VoteStatus.Nominating
        settle(round.id, { it.round(round.id)?.round?.status.let { now -> now != null && now != round.status } }, { if (opens) it.at(round.id, VoteStatus.Voting) else it }, {
            when {
                it.says("at least one") -> "Nominate at least one book first."
                it.says("nobody has voted") -> "Nobody has voted yet, so there's no winner to pick."
                it.code == ClubCareBackend.NOT_YOURS -> NOT_YOURS
                else -> "Couldn't move the round on. Try again."
            }
        }) { backend.advanceRound(round.id, round.status) }.also {
            // The winner is one of its books now.
            if (it == Outcome.Saved && !opens) club.load()
        }
    }

    /** The books stay, the votes don't. */
    suspend fun goBack(roundId: String): Outcome = one {
        settle(roundId, { it.round(roundId)?.round?.status == VoteStatus.Nominating }, { said -> said.at(roundId, VoteStatus.Nominating) }, { if (it.code == ClubCareBackend.NOT_YOURS) NOT_YOURS else "Couldn't go back to nominations. Try again." }) { backend.reopenNominations(roundId) }
    }

    suspend fun cancel(roundId: String): Outcome = one {
        settle(null, { it.round(roundId) == null }, { it.with(roundId) { null } }, { e, now ->
            when {
                now?.round(roundId)?.round?.status == VoteStatus.Closed -> "Voting is closed already, so this round stays."
                e.code == ClubCareBackend.NOT_YOURS -> NOT_YOURS
                else -> "Couldn't cancel the round. Try again."
            }
        }) { backend.cancelRound(roundId) }
    }

    /** The [count] books most of you want, into the open round or a new one. */
    suspend fun nominateTop(count: Int): Outcome = one {
        val before = said.value.open?.nominations.orEmpty().mapTo(HashSet()) { it.id }
        settle(null, { it.open?.nominations.orEmpty().any { one -> one.club && one.id !in before } }, { it }, {
            when {
                it.says("voting is already open") -> "Voting is already open. Close that round first."
                it.says("no overlaps") -> "Every overlap is already nominated or a club book."
                it.code == ClubCareBackend.NOT_YOURS -> "Only club admins can start a vote."
                else -> "Couldn't add those books. Try again."
            }
        }) { backend.nominateTop(clubId, count) }
    }

    /** Without any votes, as each step starts. */
    private fun Said.at(roundId: String, status: VoteStatus) = with(roundId) { it.copy(round = it.round.copy(status = status), ballot = emptyList(), votesIn = 0) }

    private suspend fun settle(roundId: String?, done: (Said) -> Boolean, becomes: (Said) -> Said, words: (BackendError) -> String, save: suspend () -> Unit) = settle(roundId, done, becomes, { e, _ -> words(e) }, save)

    /** Saves something that's the same done twice. It [becomes] that also when nothing can be asked after it. [done]: whether it's so, whatever was answered. It needs [roundId] to be there. */
    private suspend fun settle(roundId: String?, done: (Said) -> Boolean, becomes: (Said) -> Said, words: (BackendError, Said?) -> String, save: suspend () -> Unit): Outcome {
        try {
            save()
        } catch (e: BackendError) {
            val now = ask()
            return when {
                now == null -> refused(e, words(e, null))
                done(now) -> Outcome.Saved
                roundId != null && now.round(roundId) == null -> refused(e, ROUND_CANCELED)
                else -> refused(e, words(e, now))
            }
        }
        said.update { becomes(it).copy(at = Ticks.next()) }
        ask()
        return Outcome.Saved
    }

    private suspend fun refused(e: BackendError, words: String): Outcome {
        if (!e.isOffline) club.load()
        // The page says so itself.
        return if (club.page.value.gone) Outcome.Saved else Outcome.Failed(words.unlessOffline(e))
    }

    private var busy = false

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
        const val NOT_YOURS = "Only club admins can do that."
    }
}

internal const val ROUND_CANCELED = "That round was canceled."

/** The database tells its refusals apart by their words. */
private fun BackendError.says(words: String) = words in message.orEmpty()

/** Why a book didn't go into a round that [stands] there now, as far as that's known. */
internal fun notNominated(e: BackendError, stands: VoteStatus?): String = when {
    e.code == RoundsBackend.THERE_ALREADY -> "That book is already nominated."
    e.says("all your nominations") -> "You've used all your nominations for this round."
    stands != null && stands != VoteStatus.Nominating -> "Nominations are closed for this round."
    else -> "Couldn't nominate that book. Try again."
}.unlessOffline(e)

/** One that [me] put forward, and not the wishlists. */
internal fun Nomination.isOf(me: String) = byId == me && !club

/** Whether [me] has the book in it. */
internal fun RoundDetail.has(bookId: String, me: String) = nominations.any { it.book.id == bookId && it.isOf(me) }
