package live.bookworms.app.friends

import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.Problem
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.FillRow
import live.bookworms.app.library.FinderField
import live.bookworms.app.library.FinderSays
import live.bookworms.app.library.NEW_BOOKS
import live.bookworms.app.library.idOf
import live.bookworms.app.library.key
import live.bookworms.app.library.to
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.search.GoogleCredit
import live.bookworms.app.search.Looking
import live.bookworms.app.search.authors
import live.bookworms.app.search.facts
import live.bookworms.app.search.fresh
import live.bookworms.app.usage.CountEmpty
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.FoundBook
import live.bookworms.rules.OwnShelves
import live.bookworms.rules.Screen
import live.bookworms.rules.SearchKind
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.TopBooks

/** Books that were found for your Top 8 and are on their way to it, also after the finder closed and while the phone turns. */
internal class FindingFavorites(private val catalog: suspend (FoundBook) -> String) : ViewModel() {
    /** Their titles, by their keys. */
    val coming = mutableStateMapOf<String, String>()

    /** The ids of those that came. */
    val known = mutableStateMapOf<String, String>()

    /** Why one couldn't be added. */
    var wrong by mutableStateOf<String?>(null)
    private var put: ((SpaceBook) -> Unit)? = null
    private val waiting = mutableListOf<SpaceBook>()

    /** Where they go. Without a place those that come wait for the next. */
    fun to(place: ((SpaceBook) -> Unit)?) {
        put = place
        if (place != null) {
            waiting.forEach(place)
            waiting.clear()
        }
    }

    fun find(book: FoundBook) {
        if (book.key in coming) return
        coming[book.key] = book.title
        viewModelScope.launch {
            try {
                val id = book.bookId ?: catalog(book)
                known[book.key] = id
                SpaceBook(id, book.title, book.authors, book.coverUrl).let { found -> put?.invoke(found) ?: waiting.add(found) }
            } catch (e: BackendError) {
                wrong = BookActions.DIDNT_SAVE.unlessOffline(e)
            } finally {
                coming -= book.key
            }
        }
    }

    /** Once all of them came, or couldn't. */
    suspend fun settle() = viewModelScope.coroutineContext.job.children.forEach { it.join() }

    /** Where they were to go is gone. */
    fun left() {
        viewModelScope.coroutineContext.cancelChildren()
        coming.clear()
        waiting.clear()
        wrong = null
    }
}

/** What's found goes [to] your [top] as long as this is there, and so does the finder itself while it's [open]. */
@Composable
internal fun FindFavorites(finding: FindingFavorites, parts: PageParts, top: List<SpaceBook>, open: Boolean, change: ((List<SpaceBook>) -> List<SpaceBook>) -> Unit, close: () -> Unit) {
    fun put(book: SpaceBook) = change { TopBooks.adding(it, book) }
    SideEffect { finding.to(::put) }
    DisposableEffect(finding) { onDispose { finding.to(null) } }
    if (open) FavoriteBookSheet(parts, top, finding, ::put, { id -> change { all -> all.filter { it.id != id } } }, close)
    finding.wrong?.let { words -> Problem(words) { finding.wrong = null } }
}

/**
 * Finds a favorite: one of yours, or any other, which doesn't go in your library for it (FavoriteBookSheet
 * on the iPhone). It says how many you have, and closes by itself at the eighth.
 */
@Composable
private fun FavoriteBookSheet(parts: PageParts, top: List<SpaceBook>, finding: FindingFavorites, put: (SpaceBook) -> Unit, remove: (id: String) -> Unit, close: () -> Unit) {
    CountSheet(Screen.FindABook)
    val all by parts.shelf.books.collectAsStateWithLifecycle()
    val found by parts.finder.found.collectAsStateWithLifecycle()
    val text = rememberTextFieldState()
    val typed = text.text.trim().toString()
    val scroll = rememberScrollState()
    var asking by remember { mutableStateOf(parts.shelf.books.value == null) }
    LaunchedEffect(Unit) {
        if (asking) parts.shelf.refresh()
        asking = false
    }

    val rows = remember(all) { all.orEmpty().latest() }
    val yours = remember(typed, rows) { OwnShelves.picks(typed, rows, emptySet(), emptySet(), { it.id }) { SearchMatch.Item(it.book.title, it.book.authors, it.ownSeriesName ?: it.book.seriesName) } }
    val searching = typed.length >= SearchMatch.MIN_QUERY
    val now = found.to(typed)
    CountEmpty(SearchKind.Book, searching && now.booksAre == Looking.Done && now.books.isEmpty())
    val others = if (searching) remember(now.books, yours) { fresh(now.books, yours, emptyMap()).take(NEW_BOOKS) } else emptyList()

    AppSheet("Favorites, ${top.size} of ${TopBooks.MOST}", close, done = top.size >= TopBooks.MOST, scroll = scroll, way = "Close", full = true) {
        FinderField(text, FIND, FIND, parts.finder, scroll)
        if (yours.isNotEmpty()) {
            TitledCard("In your library") {
                Lines(yours, { it.id }) { row ->
                    val on = top.any { it.id == row.bookId }
                    FillRow(row.book.title, row.book.authors, row.coverUrl, listOf(row.book.authors.joinToString()), null, on, FAVORITES) {
                        if (on) remove(row.bookId) else put(SpaceBook(row.bookId, row.book.title, row.book.authors, row.coverUrl))
                    }
                }
            }
        }
        if (others.isNotEmpty()) {
            TitledCard(if (yours.isEmpty()) "Books" else "More books") {
                Lines(others, { it.key }) { book ->
                    val id = finding.known.idOf(book)
                    val mine = top.find { it.id == id } ?: top.find { TopBooks.same(it, book.title, book.authors) }
                    FillRow(book.title, book.authors, book.coverUrl, book.facts, book.knownLabel, mine != null, FAVORITES, busy = book.key in finding.coming) { if (mine == null) finding.find(book) else remove(mine.id) }
                }
                GoogleCredit(others)
            }
        }
        when {
            searching -> FinderSays(now, others.isNotEmpty(), yours.isNotEmpty() || others.isNotEmpty())
            yours.isEmpty() -> if (asking) Waiting("Loading your books") else Hint("Type a title or an author to find your favorites.")
        }
    }
}

/** Your books, the one you touched last first, each once. */
internal fun List<ShelfRow>.latest(): List<ShelfRow> = sortedByDescending { it.updatedAt }.distinctBy { it.bookId }

private const val FIND = "Search for a book you love"
private const val FAVORITES = "your favorites"
