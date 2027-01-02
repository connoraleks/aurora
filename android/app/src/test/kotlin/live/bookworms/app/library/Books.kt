package live.bookworms.app.library

import androidx.compose.runtime.mutableStateOf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.search.CatalogMoves

internal fun row(
    title: String, status: String = "reading", percent: Double = 0.0, author: String? = "Ana Writer", rating: Int? = null, cover: String? = null,
    finished: String? = null, updated: String = "2026-12-01T10:00:00Z", id: String = title,
) = ShelfRow(id, status, percent, updated, finished, rating, null, ShelfRow.Book("book-$id", title, listOfNotNull(author), cover))

/** A menu that only says what was asked of it, and of which copy. */
internal fun pretendMenu(does: (suspend () -> Outcome) -> Unit = {}, /** Whether it's known what's in your library. */ knows: Boolean = true, yours: (bookId: String) -> ShelfRow? = { null }, says: (String) -> Unit) = BookMenu(
    log = { says("log ${it.id}") }, finishToday = { says("finish ${it.id}") }, finishEarlier = { row, _ -> says("finish earlier ${row.id}") },
    move = { row, status -> says("$status ${row.id}") }, cover = { says("cover ${it.id}") }, recommend = { says("recommend ${it.id}") }, lend = { null }, recommendFound = { says("recommend ${it.title}") }, share = { says("share ${it.id}") }, takeOut = { says("remove ${it.id}") },
    shelves = ShelfMoves(mutableStateOf(null), { row, _, _, _ -> says("shelve ${row.id}") }, { _, _ -> Outcome.Saved }, { says("new shelf ${it.id}") }),
    stacks = StackMoves(mutableStateOf(mapOf("s1" to "Yours")), { says("unstack ${it.id}") }, { says("rename $it") }, { says("take apart $it") }),
    yours = yours, catalog = { CatalogMoves(emptySet(), emptySet(), { null }, { says("book ${it.bookId}") }, { says("share ${it.title}") }) { book, status, _ -> says("add ${book.title} to $status") }.takeIf { knows } }, does = does,
)
