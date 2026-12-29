package live.bookworms.app.series

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SeriesAnswer
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.ShelfState
import live.bookworms.app.shell.BookSeriesKey
import live.bookworms.rules.FoundBook
import live.bookworms.rules.SeriesSearch
import live.bookworms.rules.SeriesSpace

/** What a series' page shows. Your books of it are there at once, the catalogs' when they come. */
data class BookSeriesState(
    val answer: SeriesAnswer? = null,
    /** The catalogs didn't answer, and never have for this page. */
    val failed: Boolean = false,
    /** Your library didn't come, and there's nothing of it from last time either. */
    val noLibrary: Boolean = false,
    val space: SeriesSpace = SeriesSpace(),
    val author: String? = null,
    /** "Add the other 4 books". Null while your library or the catalogs' half isn't known: it would count wrong. */
    val addRest: String? = null,
    /** What one press of that adds. */
    val rest: List<FoundBook> = emptyList(),
    /** What stands under the books, or in their place. */
    val note: String? = null,
)

/** The page of one series of books, for as long as it's open. */
class BookSeriesModel(private val backend: Backend, private val shelf: ShelfModel, val series: BookSeriesKey) : ViewModel() {
    private data class Catalog(val answer: SeriesAnswer? = null, val failed: Boolean = false)

    private val catalog = MutableStateFlow(Catalog())
    val state: StateFlow<BookSeriesState> = combine(shelf.books, shelf.state, catalog, ::now).stateIn(viewModelScope, SharingStarted.Eagerly, now(shelf.books.value, shelf.state.value, catalog.value))

    init {
        viewModelScope.launch { load() }
    }

    private fun now(books: List<ShelfRow>?, library: ShelfState, catalog: Catalog): BookSeriesState {
        val (answer, failed) = catalog
        val author = series.author ?: answer?.author
        val space = SeriesSearch.space(series.name, author, books.orEmpty().sortedByDescending { it.updatedAt }.map { it.authorCopy() }, answer?.books.orEmpty())
        val empty = space.tiles.isEmpty()
        val noLibrary = books == null && library is ShelfState.Failed
        return BookSeriesState(
            answer, failed, noLibrary, space, author ?: space.tiles.firstOrNull { it.status != null }?.authors?.firstOrNull(),
            addRest = if (answer == null || books == null) null else SeriesSearch.addRestLabel(space.mine, space.missing.size),
            rest = space.missing.take(SeriesSearch.ADD_MOST).mapNotNull { it.candidate },
            note = when {
                answer != null -> if (empty) "No books found." else "Couldn't load your library. Try again in a moment.".takeIf { noLibrary }
                failed -> "Couldn't load the whole series. Try again in a moment."
                empty -> "Loading the series…"
                else -> "Loading the rest of the series…"
            },
        )
    }

    /** Asks for both halves. It waits for the catalogs' alone: with your library come slower answers this page doesn't show. */
    suspend fun load() {
        viewModelScope.launch { shelf.load() }
        catalog.update { it.copy(failed = false) }
        try {
            val answer = backend.seriesBooks(series.name, series.author)
            catalog.update { it.copy(answer = answer) }
        } catch (_: BackendError) {
            catalog.update { it.copy(failed = it.answer == null) }
        }
    }
}
