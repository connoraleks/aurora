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
import live.bookworms.app.data.MyClub
import live.bookworms.app.friends.Ticks
import live.bookworms.rules.Quest

/** A [club] of yours and what it's on. */
data class ClubQuests(val club: MyClub, val quests: List<Quest>)

/** What your clubs are reading toward this month. None of it is kept on the phone. */
class YourQuestsModel(private val backend: Backend, private val clubs: ClubStore) : ViewModel() {
    /** What the database said, asked for [at] that time (Ticks). */
    private data class Said(val quests: Map<String, List<Quest>> = emptyMap(), val at: Long = 0)

    private val said = MutableStateFlow(Said())

    /** Only the clubs that are on one. */
    val quests: StateFlow<List<ClubQuests>> = combine(said, clubs.lists) { said, lists ->
        lists?.clubs.orEmpty().map { club -> ClubQuests(club, said.quests[club.id].orEmpty().filter { !it.earned }) }.filter { it.quests.isNotEmpty() }
    }.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    /** Each time the page comes up. A club that can't be asked stays as it was. */
    suspend fun load() = viewModelScope.launch {
        clubs.load()
        val at = Ticks.next()
        val fresh = clubs.lists.value?.clubs.orEmpty().map { club ->
            async {
                club.id to try {
                    backend.clubQuests(club.id)
                } catch (_: BackendError) {
                    said.value.quests[club.id].orEmpty()
                }
            }
        }.awaitAll().toMap()
        said.update { if (at < it.at) it else Said(fresh, at) }
    }.join()
}
