package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.book.reported
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.PeopleBackend
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Someone
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason

/** Somebody's page as it's known: [who] is null until then. [gone]: there's nobody by that name, or nobody you may see. [met]: whose page it was, also when it's gone. */
data class KnownPerson(val who: Someone? = null, val gone: Boolean = false, val old: Old? = null, val met: Person? = who?.person)

/** Somebody's page, by their [username]. It opens with what this phone last saw of it. */
class PersonModel(private val backend: PeopleBackend, private val store: FriendStore, private val copies: SavedCopies, private val userId: String, private val username: String) : ViewModel() {
    private val now = MutableStateFlow(KnownPerson())
    val page: StateFlow<KnownPerson> = now.asStateFlow()

    private val copy = FriendStore.pageOf(username)

    /** One question at a time, so what you may see is never what you could see before. */
    private val turn = Mutex()

    /** Each time the page comes up: what they let you see may have changed. */
    suspend fun load() = viewModelScope.launch {
        turn.withLock {
            if (now.value == KnownPerson()) copies.read(userId, copy, Someone.serializer())?.let { now.value = KnownPerson(it) }
            try {
                val fresh = backend.someone(username)
                now.value = KnownPerson(fresh, gone = fresh == null, met = fresh?.person ?: now.value.met)
                if (fresh == null) copies.remove(userId, copy) else copies.write(userId, copy, Someone.serializer(), fresh)
            } catch (e: BackendError) {
                now.update { it.copy(old = if (e.isOffline) Old.Offline else Old.Failed) }
            }
        }
    }.join()

    fun again() {
        viewModelScope.launch { load() }
    }

    suspend fun report(person: Person, reason: ReportReason, details: String): Outcome = reported { backend.report(person.id, reason, details) }

    /** Friends may see more, so the page is asked again. */
    suspend fun accept(person: Person): Outcome = store.accept(person).also { if (it == Outcome.Saved) load() }
}
