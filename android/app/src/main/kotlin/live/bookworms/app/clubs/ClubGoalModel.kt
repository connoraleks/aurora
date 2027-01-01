package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Instant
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
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubGoalsBackend
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.GoalRow
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.ClubGoal

/**
 * A club's goal: the year's the page is on in [row], null until it's known, and who added most to it. [next] is
 * next year's in December, for who can set it or once it's set. [old] when the last try to ask failed.
 */
data class KnownGoal(val row: GoalRow? = null, val next: GoalRow? = null, val leaders: List<Pair<ClubMember, Int>> = emptyList(), val old: Old? = null)

/**
 * A club's goal, for the [year] somebody asked for when that has one, and else for the one the club is about
 * now. Who you blocked and who isn't in it anymore isn't among those who add to it. None of it is kept on the phone.
 */
class ClubGoalModel(
    private val backend: Backend, private val club: ClubModel, friends: FriendStore, private val clubId: String, private val year: Int?, private val notes: Notes, private val now: () -> Instant = Instant::now,
) : ViewModel() {
    /** What the database said, asked for [at] that time (Ticks). */
    private data class Said(val row: GoalRow? = null, val next: GoalRow? = null, val at: Long = 0, val old: Old? = null)

    private val said = MutableStateFlow(Said())

    val page: StateFlow<KnownGoal> = combine(said, friends.lists, club.page) { said, lists, club ->
        if (club.gone) return@combine KnownGoal()
        val blocked = lists?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        val here = club.club?.members.orEmpty().filter { it.userId !in blocked }.associateBy { it.userId }
        // Names come with the club, and a page that fills up bit by bit moves under your eyes.
        if (club.club == null && club.old == null) KnownGoal() else KnownGoal(said.row, said.next, said.row?.leaders.orEmpty().mapNotNull { one -> here[one.userId]?.let { it to one.amount } }, said.old)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, KnownGoal())

    init {
        viewModelScope.launch { club.page.map { it.gone }.distinctUntilChanged().collect { gone -> if (gone) said.value = Said() } }
    }

    /** Each time the page comes up. */
    suspend fun load() = viewModelScope.launch {
        launch { club.load() }
        ask()
    }.join()

    private suspend fun ask() {
        val at = Ticks.next()
        val answer = try {
            coroutineScope {
                val asked = year?.let { async { backend.clubGoal(clubId, it) } }
                val about = async { backend.clubGoal(clubId) }
                // The page can do without, and keeps what it knew of it.
                val later = ClubGoal.nextYear(now())?.let { next ->
                    async {
                        try {
                            backend.clubGoal(clubId, next)
                        } catch (_: BackendError) {
                            said.value.run { listOfNotNull(row, this.next).find { it.year == next } }
                        }
                    }
                }
                val row = asked?.await()?.takeIf { it.goal != null } ?: about.await()
                Said(row, later?.await()?.takeIf { it.year == row?.year?.plus(1) && (it.goal != null || it.canEdit) }, at)
            }
        } catch (e: BackendError) {
            said.update { it.copy(old = if (e.isOffline) Old.Offline else Old.Failed) }
            return
        }
        said.update { if (at < it.at || club.page.value.gone) it else answer }
    }

    private var busy = false

    /** Without a [target] there's none for that year anymore. */
    suspend fun set(year: Int, kind: ClubGoal.Kind, target: Int?): Outcome {
        if (busy) return Outcome.Busy
        busy = true
        return viewModelScope.outlasting(notes) {
            try {
                save(year, kind, target)
            } finally {
                busy = false
            }
        }
    }

    private suspend fun save(year: Int, kind: ClubGoal.Kind, target: Int?): Outcome {
        try {
            backend.setClubGoal(clubId, year, kind, target)
        } catch (e: BackendError) {
            if (!e.isUnsure || !isSo(year, kind, target)) {
                if (!e.isUnsure) club.load()
                // You aren't in it anymore, which is said already.
                if (club.page.value.gone) return Outcome.Busy
                ask()
                return Outcome.Failed(
                    when (e.code) {
                        ClubCareBackend.NOT_YOURS -> "Only the club's owner or an admin can set its goal."
                        ClubGoalsBackend.NOT_THAT -> "That goal can't be saved."
                        else -> (if (target == null) "Couldn't remove the goal. Try again." else "Couldn't save the goal. Try again.").unlessOffline(e)
                    },
                )
            }
        }
        // It's so, also when nobody can say how far it is now.
        val at = Ticks.next()
        said.update { it.copy(row = it.row?.becomes(year, kind, target), next = it.next?.becomes(year, kind, target), at = at) }
        ask()
        return Outcome.Saved
    }

    private suspend fun isSo(year: Int, kind: ClubGoal.Kind, target: Int?): Boolean = try {
        backend.clubGoal(clubId, year).let { row -> row != null && row.goal?.target == target && (target == null || row.goal?.kind == kind) }
    } catch (_: BackendError) {
        false
    }

    /** What was read stays with a goal of the same kind. */
    private fun GoalRow.becomes(year: Int, kind: ClubGoal.Kind, target: Int?): GoalRow {
        if (this.year != year) return this
        val same = goal?.kind == kind && target != null
        val now = copy(goal = target?.let { ClubGoal.Goal(kind, it, if (same) goal!!.progress else 0, year) })
        return if (same) now else now.copy(contributors = 0, mine = mine?.let { 0 }, leaders = emptyList())
    }
}
