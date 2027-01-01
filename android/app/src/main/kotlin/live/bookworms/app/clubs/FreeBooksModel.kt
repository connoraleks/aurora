package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FreeBook
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.search.Looking
import live.bookworms.rules.SearchMatch

/**
 * The free books for [query], the words in the box: with too few of them some classics to start from. While they're
 * [Looking.Loading], the ones from before that fit too. [why] they didn't come. What you [added] stays in its place, by
 * its key, as do those that are on their way in ([busy]) and why one was [refused].
 */
data class FreeNow(
    val query: String = "", val books: List<FreeBook> = emptyList(), val are: Looking = Looking.Idle, val why: String? = null,
    val added: Set<String> = emptySet(), val busy: Set<String> = emptySet(), val refused: Map<String, String> = emptyMap(),
) {
    val isSearch: Boolean get() = query.length >= SearchMatch.MIN_QUERY
}

/** Looks for free books to put in a club's [library], a moment after you stop typing. */
class FreeBooksModel(private val library: ClubLibraryModel) : ViewModel() {
    private val state = MutableStateFlow(FreeNow())
    val now: StateFlow<FreeNow> = state.asStateFlow()

    private var classics: List<FreeBook>? = null
    private var asking: Job? = null

    /** What's done while the sheet is there. */
    private var here = SupervisorJob(viewModelScope.coroutineContext.job)

    /** [text] is in the box. What's known for it isn't asked again. */
    fun look(text: String) {
        val query = text.trim().takeIf { it.length >= SearchMatch.MIN_QUERY }.orEmpty()
        val was = state.value
        if (query == was.query && (was.are == Looking.Loading || was.are == Looking.Done)) return
        asking?.cancel()
        val known = classics.takeIf { query.isEmpty() }
        val fits = known ?: was.books.takeIf { was.isSearch && query.isNotEmpty() }.orEmpty().filter { SearchMatch.score(query, it.title, it.authors) > 0 }
        state.update { it.copy(query = query, books = fits, are = if (known == null) Looking.Loading else Looking.Done, why = null) }
        if (known != null) return
        asking = viewModelScope.launch(here) {
            if (query.isNotEmpty()) delay(PAUSE)
            try {
                val found = library.find(query)
                if (query.isEmpty()) classics = found
                state.update { it.copy(books = found, are = Looking.Done) }
            } catch (e: BackendError) {
                state.update { it.copy(books = emptyList(), are = Looking.Failed, why = e.forReader ?: UNREACHABLE.unlessOffline(e)) }
            }
        }
    }

    fun again() = look(state.value.query)

    fun add(book: FreeBook) {
        val key = book.key
        if (state.value.run { key in busy || key in added }) return
        state.update { it.copy(busy = it.busy + key, refused = it.refused - key) }
        viewModelScope.launch(here) {
            val came = library.add(book)
            state.update {
                it.copy(busy = it.busy - key, added = if (came == Outcome.Saved) it.added + key else it.added, refused = if (came is Outcome.Failed) it.refused + (key to came.words) else it.refused)
            }
        }
    }

    /** The sheet is gone. What's still on its way in goes on, and is told when it fails. */
    fun left() {
        here.cancel()
        here = SupervisorJob(viewModelScope.coroutineContext.job)
        classics = null
        state.value = FreeNow()
    }

    private companion object {
        val PAUSE = 350.milliseconds
        const val UNREACHABLE = "The free libraries aren't answering right now. Try again in a minute."
    }
}
