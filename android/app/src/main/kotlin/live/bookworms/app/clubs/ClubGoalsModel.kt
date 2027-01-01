package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.GoalRow
import live.bookworms.app.data.MyClub
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.Old

/**
 * Your [clubs], null until they're known, and each one's goal by its id, for those that could be asked. [old] when
 * the last try to ask failed for any of it.
 */
data class YourGoals(val clubs: List<MyClub>? = null, val goals: Map<String, GoalRow> = emptyMap(), val old: Old? = null)

/** The goal each of your clubs is about now. None of it is kept on the phone. */
class ClubGoalsModel(private val backend: Backend, private val clubs: ClubStore) : ViewModel() {
    /** What the database said, asked for [at] that time (Ticks), which is none before the first. */
    private data class Said(val goals: Map<String, GoalRow> = emptyMap(), val at: Long = 0, val old: Old? = null)

    private val said = MutableStateFlow(Said())

    val page: StateFlow<YourGoals> = combine(said, clubs.lists, clubs.trouble) { said, lists, trouble ->
        // The one club's goal has its own page, and several come all at once.
        YourGoals(lists?.clubs?.takeIf { it.size < 2 || said.at > 0 }, said.goals, trouble ?: said.old)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, YourGoals())

    /** Each time the page comes up. */
    suspend fun load() = viewModelScope.launch {
        clubs.load()
        val at = Ticks.next()
        val all = clubs.lists.value?.clubs.orEmpty()
        if (all.size < 2) return@launch
        var failed: BackendError? = null
        val fresh = all.map { club ->
            async {
                try {
                    backend.clubGoal(club.id)?.let { club.id to it }
                } catch (e: BackendError) {
                    failed = e
                    said.value.goals[club.id]?.let { club.id to it }
                }
            }
        }.awaitAll().filterNotNull().toMap()
        said.update { if (at < it.at) it else Said(fresh, at, failed?.let { e -> if (e.isOffline) Old.Offline else Old.Failed }) }
    }.join()
}
