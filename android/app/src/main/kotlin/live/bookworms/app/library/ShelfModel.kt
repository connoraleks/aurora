package live.bookworms.app.library

import android.os.SystemClock
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.rules.Bookcase
import live.bookworms.rules.ShelfBook

/** One shelf of the Library, with its books in order. */
data class Shelf(val key: String, val title: String, val books: List<ShelfRow>)

/** Why the books on the page are from last time. */
enum class Old { Offline, Failed }

sealed interface ShelfState {
    data object Loading : ShelfState

    /** [count] is all of your books, [read] the ones you finished. */
    data class Books(val shelves: List<Shelf>, val count: Int, val read: Int, val old: Old? = null) : ShelfState

    /** The service said so. */
    data object Empty : ShelfState

    /** Nothing came, and there's nothing from last time either. [offline]: no connection. */
    data class Failed(val offline: Boolean) : ShelfState
}

/**
 * Your books: last time's at once, then as they are now. A load is the model's own, so it goes on
 * when the page that asked goes away, and ends when you sign out.
 */
class ShelfModel(
    private val backend: Backend,
    private val copies: SavedCopies,
    private val userId: String,
    private val clock: () -> Long = SystemClock::elapsedRealtime,
) : ViewModel() {
    private val now = MutableStateFlow<ShelfState>(ShelfState.Loading)
    val state: StateFlow<ShelfState> = now.asStateFlow()

    private var asking: Job? = null
    private var loadedAt: Long? = null

    /** Unless [force]d it joins a load that's under way, and leaves books from the last minute alone. */
    suspend fun load(force: Boolean = false) {
        if (!force) {
            asking?.takeIf { it.isActive }?.let { return it.join() }
            loadedAt?.let { if (clock() - it < FRESH_FOR) return }
        }
        asking?.cancel()
        viewModelScope.launch { fetch() }.also { asking = it }.join()
    }

    private suspend fun fetch() {
        if (now.value == ShelfState.Loading) {
            // An empty copy could be long out of date, so that one waits for the answer.
            copies.read(userId, COPY, rows)?.takeIf { it.isNotEmpty() }?.let { now.value = shelved(it) }
        }
        val fresh = try {
            backend.library()
        } catch (error: BackendError) {
            loadedAt = null
            val before = now.value
            now.value = if (before is ShelfState.Books) before.copy(old = if (error.isOffline) Old.Offline else Old.Failed) else ShelfState.Failed(error.isOffline)
            return
        }
        loadedAt = clock()
        now.value = if (fresh.isEmpty()) ShelfState.Empty else shelved(fresh)
        copies.write(userId, COPY, rows, fresh)
    }

    private fun shelved(books: List<ShelfRow>): ShelfState.Books {
        val byId = books.associateBy { it.id }
        val shelves = Bookcase.byStatus(books.map { ShelfBook(it.id, it.status, it.updatedAt, it.finishedOn) })
            .map { Shelf(it.key, it.title, it.ids.map(byId::getValue)) }
        return ShelfState.Books(shelves, count = books.size, read = books.count { it.status == "finished" })
    }

    private companion object {
        const val COPY = "library"
        const val FRESH_FOR = 60_000
        val rows = ListSerializer(ShelfRow.serializer())
    }
}
