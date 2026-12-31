package live.bookworms.app.friends

import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.FillRow
import live.bookworms.app.library.FinderField
import live.bookworms.app.library.FinderSays
import live.bookworms.app.library.NEW_BOOKS
import live.bookworms.app.library.idOf
import live.bookworms.app.library.key
import live.bookworms.app.library.to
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


/**
 * Finds a favorite: one of yours, or any other, which doesn't go in your library for it (FavoriteBookSheet
 * on the iPhone). It says how many you have, and closes by itself at the eighth. [find] adds one that was
 * found, [adding] are the keys of those on their way, and [known] has the ids of those that came.
 */
@Composable
internal fun FavoriteBookSheet(
    parts: PageParts, top: List<SpaceBook>, known: Map<String, String>, adding: Set<String>, put: (SpaceBook) -> Unit, remove: (id: String) -> Unit, find: (FoundBook) -> Unit, close: () -> Unit,
) {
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

    val rows = remember(all) { all.orEmpty().sortedByDescending { it.updatedAt }.distinctBy { it.bookId } }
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
                    val id = known.idOf(book)
                    val mine = top.find { it.id == id } ?: top.find { TopBooks.same(it, book.title, book.authors) }
                    FillRow(book.title, book.authors, book.coverUrl, book.facts, book.knownLabel, mine != null, FAVORITES, busy = book.key in adding) { if (mine == null) find(book) else remove(mine.id) }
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

private const val FIND = "Search for a book you love"
private const val FAVORITES = "your favorites"
