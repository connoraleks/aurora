package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.runningFold
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.DuelWith
import live.bookworms.app.data.LeagueBackend
import live.bookworms.app.data.LeaguePlace
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Days
import live.bookworms.rules.Duel
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.DuelStatus
import live.bookworms.rules.Duels
import live.bookworms.rules.LeagueLine

/**
 * This week in the league, the [last] one, and your duels. Each is null until it's known, and may be
 * old when the last try to ask it failed. There's nobody in the [places] when you haven't [joined].
 */
data class KnownLeague(
    val joined: Boolean? = null, val places: List<LeaguePlace>? = null, val last: List<LeaguePlace>? = null, val duels: List<DuelWith>? = null,
    val old: Old? = null, val lastOld: Old? = null, val duelsOld: Old? = null,
) {
    /** They wait for your answer. */
    fun invitations(me: String): List<DuelWith> = duels.orEmpty().filter { it.duel.status == DuelStatus.Pending && it.duel.opponentId == me }

    /** What's on, and what you asked for. */
    fun running(me: String): List<DuelWith> = duels.orEmpty().filter { it.duel.status == DuelStatus.Active || it.duel.status == DuelStatus.Pending && it.duel.opponentId != me }

    val results: List<DuelWith> get() = duels.orEmpty().filter { it.duel.status == DuelStatus.Finished }

    /** Null while it's asked where you are. When that can't be asked, it still leads to the page. */
    fun line(me: String): LeagueLine? {
        val asked = invitations(me).size
        val on = duels.orEmpty().count { it.duel.status == DuelStatus.Active }
        if (joined != null && places != null) return LeagueLine.of(joined, places.find { it.person.id == me }?.row, places.size, asked, on)
        if (old == null) return null
        return LeagueLine.of(false, null, 0, asked, on).let { if (asked + on > 0) it else it.copy(detail = if (old == Old.Offline) "Connect to see the league" else "Couldn't load the league") }
    }
}

/**
 * The weekly league and your duels, for every page that shows some of it, and the only thing that
 * changes it. The database counts it all, so nothing of it is kept on the phone and nothing shows
 * before it's saved. A friend is told of a challenge, so one whose answer got lost is looked for
 * before it can be sent again.
 *
 * Whoever you block is off all of it from that moment on, and who's no longer your friend off the board.
 */
class LeagueStore(
    private val backend: LeagueBackend, friends: FriendStore, private val me: String, val notes: Notes, private val zone: () -> ZoneId = ZoneId::systemDefault, private val now: () -> Instant = Instant::now,
) : ViewModel() {
    private val said = MutableStateFlow(KnownLeague())

    /** Who's your friend now, who was while the app is open, and whom you blocked. */
    private class Circle(val friends: Set<String> = emptySet(), val were: Set<String> = emptySet(), val blocked: Set<String> = emptySet()) {
        // Your friends may be older than the board, so somebody who never was one in here stays.
        fun sees(id: String) = id !in blocked && (id !in were || id in friends)
    }

    val known: StateFlow<KnownLeague> = combine(
        said,
        friends.lists.runningFold(Circle()) { before, lists ->
            if (lists == null) before else lists.friends.mapTo(HashSet()) { it.id }.let { now -> Circle(now, before.were + now, lists.blocked.mapTo(HashSet()) { it.id }) }
        },
    ) { all, circle ->
        fun List<LeaguePlace>.seen() = filter { it.person.id == me || circle.sees(it.person.id) }
        all.copy(places = all.places?.seen(), last = all.last?.seen(), duels = all.duels?.filter { it.other.id !in circle.blocked })
    }.stateIn(viewModelScope, SharingStarted.Eagerly, KnownLeague())

    /** One question at a time, and what was saved is laid over the answers in turn too, so an older one never undoes it. */
    private val turn = Mutex()
    private var askedAt: Instant? = null
    private var lastAskedAt: Instant? = null

    private fun isFresh(asked: Instant?) = asked != null && Duration.between(asked, now()) < FriendStore.GAP

    /** This week and your duels. Not again when they were just asked, unless [force]. What can't be asked stays as it was. */
    suspend fun load(force: Boolean = false) = viewModelScope.launch {
        turn.withLock { if (force || !isFresh(askedAt)) ask() }
    }.join()

    suspend fun loadLast(force: Boolean = false) = viewModelScope.launch {
        turn.withLock { if (force || said.value.last == null || !isFresh(lastAskedAt)) askLast() }
    }.join()

    private suspend fun ask() {
        askedAt = null
        var all = true
        coroutineScope {
            launch { if (!askBoard()) all = false }
            launch { if (!askDuels()) all = false }
        }
        if (all) askedAt = now()
        val monday = said.value.places?.firstOrNull()?.row?.weekStart ?: return
        val last = said.value.last?.firstOrNull()?.row?.weekStart ?: return
        // A new week began since.
        if (Days.addDays(last, 7) != monday) {
            said.update { it.copy(last = null) }
            askLast()
        }
    }

    private suspend fun askBoard(): Boolean = asked({ copy(old = it) }) {
        val board = backend.league(0, zone())
        said.update { it.copy(joined = board.joined, places = board.places, last = it.last.takeIf { board.joined }) }
    }

    private suspend fun askDuels(): Boolean = asked({ copy(duelsOld = it) }) {
        val duels = backend.duels()
        said.update { it.copy(duels = duels) }
    }

    private suspend fun askLast() {
        lastAskedAt = null
        val at = now()
        if (asked({ copy(lastOld = it) }) { backend.league(1, zone()).let { board -> said.update { it.copy(last = board.places.takeIf { board.joined }) } } }) lastAskedAt = at
    }

    private suspend fun asked(old: KnownLeague.(Old?) -> KnownLeague, ask: suspend () -> Unit): Boolean {
        val trouble = try {
            ask()
            null
        } catch (e: BackendError) {
            if (e.isOffline) Old.Offline else Old.Failed
        }
        said.update { it.old(trouble) }
        return trouble == null
    }

    // Changes

    /** Your friends in it see your week from then on, and you theirs. Leaving takes you off at once. */
    suspend fun join(joined: Boolean): Outcome = one {
        try {
            backend.setLeagueJoined(joined)
        } catch (e: BackendError) {
            if (!e.isUnsure || !turn.withLock { askBoard() } || said.value.joined != joined) return@one Outcome.Failed(BookActions.DIDNT_SAVE.unlessOffline(e))
        }
        saved { it.copy(joined = joined, places = if (joined) null else emptyList(), last = null) }
    }

    private data class Challenge(val opponent: String, val metric: DuelMetric, val days: Int?, val bookId: String?)

    /** Those whose answer got lost, each with the duels there were before it. */
    private val unheard = HashMap<Challenge, Set<String>>()

    /** For so many [days], or through a book. They're told. */
    suspend fun challenge(opponent: String, metric: DuelMetric, days: Int?, bookId: String?): Outcome = one {
        val ask = Challenge(opponent, metric, days, bookId)
        if (said.value.duels == null) turn.withLock { askDuels() }
        val earlier = unheard.remove(ask)
        val before = earlier ?: said.value.duels.orEmpty().mapTo(HashSet()) { it.duel.id }
        try {
            backend.createDuel(opponent, metric, days, bookId, zone())
        } catch (e: BackendError) {
            fun Duel.isIt() = id !in before && challengerId == me && ask == Challenge(opponentId, this.metric, this.days, this.bookId) && status != DuelStatus.Finished
            val isThere = looked { all -> all.any { it.duel.isIt() } }
            // Only one whose answer got lost, now or the time before, can be there. After a plain no it's another one.
            if (isThere && (e.isUnsure || earlier != null)) return@one Outcome.Saved
            if (e.isUnsure) unheard[ask] = before
            return@one failed(e, "That duel can't be started.", "Couldn't send the challenge. Try again.")
        }
        saved { it }
    }

    /** Starts it, or takes it away. A friend you turn down isn't told. */
    suspend fun answer(id: String, accept: Boolean): Outcome = one {
        try {
            backend.answerDuel(id, accept, zone())
        } catch (e: BackendError) {
            if (looked { all -> all.find { it.duel.id == id }.let { if (accept) it?.duel?.status == DuelStatus.Active else it == null } }) return@one Outcome.Saved
            return@one failed(e, "That invitation is no longer open.")
        }
        if (accept) saved { it.with(id) { duel -> duel.copy(status = DuelStatus.Active, endsAt = duel.days?.let { days -> "${now() + Duration.ofDays(days.toLong())}" }, challengerScore = 0.0, opponentScore = 0.0) } } else saved { it.without(id) }
    }

    /** Takes back an invitation of yours, or ends a race for you both. */
    suspend fun cancel(id: String): Outcome = one {
        try {
            backend.cancelDuel(id)
        } catch (e: BackendError) {
            if (looked { all -> all.none { it.duel.id == id } }) return@one Outcome.Saved
            return@one failed(e, "That duel can't be called off.")
        }
        saved { it.without(id) }
    }

    private fun KnownLeague.with(id: String, change: (Duel) -> Duel) = copy(duels = duels?.map { if (it.duel.id == id) it.copy(duel = change(it.duel)) else it })

    private fun KnownLeague.without(id: String) = copy(duels = duels?.filter { it.duel.id != id })

    /** Whether the database has it that way, after it didn't say yes. The page shows what's so now. */
    private suspend fun looked(isSo: (List<DuelWith>) -> Boolean): Boolean = turn.withLock { askDuels() } && isSo(said.value.duels.orEmpty())

    /** It [becomes] that also when nothing can be asked after it. */
    private suspend fun saved(becomes: (KnownLeague) -> KnownLeague): Outcome = turn.withLock {
        said.update(becomes)
        ask()
        Outcome.Saved
    }

    /** A duel that can't be: the database says why. */
    private fun failed(e: BackendError, no: String, otherwise: String = BookActions.DIDNT_SAVE) =
        Outcome.Failed(if (e.code == LeagueBackend.NOT_THAT) Duels.says(e.message.orEmpty()) ?: no else otherwise.unlessOffline(e))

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
}
