package live.bookworms.app.author

import androidx.compose.runtime.getValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import live.bookworms.app.data.AuthorAnswer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.AuthorKey
import live.bookworms.rules.AuthorCopy
import live.bookworms.rules.AuthorPage
import live.bookworms.rules.AuthorSearch
import live.bookworms.rules.AuthorSpace

/** What an author's page shows. Your books by them are there at once, the catalog's when they come. */
data class AuthorState(
    val answer: AuthorAnswer? = null,
    /** The catalog didn't answer, and never has for this page. */
    val failed: Boolean = false,
    val space: AuthorSpace = AuthorPage.space(emptyList(), emptyList(), emptyMap()),
    /** What stands under the books, or in their place. */
    val note: String? = null,
    /** Null until it's known. */
    val favorite: Boolean? = null,
    val saving: Boolean = false,
)

/** One author's page, for as long as it's open. */
class AuthorModel(private val backend: Backend, private val shelf: ShelfModel, val author: AuthorKey) : ViewModel() {
    /** What was asked for here. [picked] is what you tapped, until the website said so too. */
    private data class Rest(val answer: AuthorAnswer? = null, val failed: Boolean = false, val picked: Boolean? = null, val saving: Boolean = false)

    private val rest = MutableStateFlow(Rest())
    val state: StateFlow<AuthorState> = combine(shelf.books, rest) { _, _ -> now() }.stateIn(viewModelScope, SharingStarted.Eagerly, now())

    init {
        viewModelScope.launch { shelf.load() }
        viewModelScope.launch { load() }
    }

    private fun now(): AuthorState {
        val books = shelf.books.value.orEmpty()
        val (answer, failed, picked, saving) = rest.value
        val mine = AuthorSearch.byAuthor(books, author.name) { it.book.authors }.sortedByDescending { it.updatedAt }.map {
            AuthorCopy(it.id, it.status, it.rating, it.bookId, it.coverUrl, it.totalPages ?: it.book.pageCount, it.book.publishedYear, it.seriesSource())
        }
        val space = AuthorPage.space(mine, answer?.books.orEmpty(), AuthorPage.readInSeries(books.map { it.status to it.seriesSource() }))
        val empty = space.series.isEmpty() && space.standalone.isEmpty()
        val note = when {
            answer != null -> "No books found.".takeIf { empty }
            failed -> "Couldn't load the books by ${author.name}. Try again in a moment."
            empty -> "Loading their books…"
            else -> "Loading the rest of their books…"
        }
        return AuthorState(answer, failed, space, note, picked ?: answer?.let { it.favorite ?: false }, saving)
    }

    suspend fun load() {
        rest.update { it.copy(failed = false) }
        try {
            val answer = backend.authorPage(author.name, author.openLibraryKey)
            rest.update { it.copy(answer = answer) }
        } catch (_: BackendError) {
            rest.update { it.copy(failed = it.answer == null) }
        }
    }

    /** Shown before the website answers, and taken back when it isn't saved, which [say] tells. */
    fun setFavorite(on: Boolean, say: (String) -> Unit) {
        val before = state.value.favorite ?: return
        if (rest.value.saving) return
        rest.update { it.copy(picked = on, saving = true) }
        viewModelScope.launch {
            // It's saved even when the page closes meanwhile.
            withContext(NonCancellable) {
                val saved = try {
                    backend.setFavoriteAuthor(author.name, on)
                    on
                } catch (e: BackendError) {
                    val there = if (e.isUnsure) saved() else null
                    if (there != on) say("Couldn't save. ${BookActions.reason(e)}")
                    there ?: before
                }
                rest.update { it.copy(picked = saved, saving = false) }
            }
        }
    }

    /** What the website has, after an answer that got lost. */
    private suspend fun saved(): Boolean? = try {
        backend.authorPage(author.name, author.openLibraryKey).favorite
    } catch (_: BackendError) {
        null
    }
}
