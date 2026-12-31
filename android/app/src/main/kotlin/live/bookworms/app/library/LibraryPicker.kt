package live.bookworms.app.library

import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Waiting
import live.bookworms.app.shell.Tab.Search

/** So many books show at once. Typing finds the others. */
private const val MOST = 60

/**
 * Picks one of your books that others may see, the ones you want to read first (LibraryBookPicker on
 * the iPhone). None is offered until it's known which are private. Where a private one stays
 * hidden from others by itself, [all] are offered, the ones you were last in first.
 */
@Composable
fun LibraryPicker(title: String, shelf: ShelfModel, except: Set<String>, pick: (ShelfRow) -> Unit, all: Boolean = false, close: () -> Unit) {
    val books by shelf.books.collectAsStateWithLifecycle()
    val private by shelf.private.collectAsStateWithLifecycle()
    val typed = rememberTextFieldState()
    val scope = rememberCoroutineScope()
    var asking by remember { mutableStateOf(false) }
    var done by remember { mutableStateOf(false) }
    fun ask() = scope.launch {
        asking = true
        shelf.refresh()
        asking = false
    }
    LaunchedEffect(Unit) { if (shelf.books.value == null || !all && shelf.private.value == null) ask() }
    AppSheet(title, close, done = done) {
        val mine = books
        val hidden = if (all) emptySet() else private
        if (mine == null || hidden == null) {
            if (asking) {
                Waiting("Loading your books")
            } else {
                Hint(if (mine == null) "Couldn't load your books. Check your connection and try again." else "Couldn't check which of your books are private. Check your connection and try again.")
                SmallPill("Try again", { ask() })
            }
            return@AppSheet
        }
        Choices(remember(mine, hidden) { if (all) mine.sortedByDescending { it.updatedAt }.distinctBy { it.bookId } else mine.filter { it.id !in hidden }.sortedBy { it.status != "want_to_read" } }, typed, except) {
            if (!done) pick(it)
            done = true
        }
    }
}

/** Picks one of these [books] of yours, in their order. */
@Composable
fun BookPicker(title: String, books: List<ShelfRow>, pick: (ShelfRow) -> Unit, close: () -> Unit) {
    val typed = rememberTextFieldState()
    var done by remember { mutableStateOf(false) }
    AppSheet(title, close, done = done) {
        Choices(books, typed) {
            if (!done) pick(it)
            done = true
        }
    }
}

/** The books, and what's [typed] to find one. Those left out by [except] would only be there twice. */
@Composable
private fun Choices(books: List<ShelfRow>, typed: TextFieldState, except: Set<String> = emptySet(), pick: (ShelfRow) -> Unit) {
    if (books.isEmpty()) return Hint("Books you add to your Library show up here to pick from.")
    GlassField(typed, "Search your library", keyboard = KeyboardOptions(imeAction = ImeAction.Search))
    val words = typed.text.trim().toString()
    val found = books.filter { it.bookId !in except && (words.isEmpty() || it.book.title.contains(words, ignoreCase = true) || it.book.authors.any { name -> name.contains(words, ignoreCase = true) }) }
    if (found.isEmpty()) Hint("No matches in your library.")
    Lines(found.take(MOST), { it.id }) { row ->
        val authors = row.book.authors.joinToString(", ")
        OpenRow(row.book.title, listOf(authors), { pick(row) }, Modifier.semantics { contentDescription = listOf(row.book.title, authors).filter { it.isNotEmpty() }.joinToString(", ") }, chevron = false) {
            BookCover(row.book.title, row.book.authors.firstOrNull(), row.coverUrl, Modifier.width(36.dp).clearAndSetSemantics {}, small = true)
        }
    }
    if (found.size > MOST) Hint("Type a title or an author to find the others.")
}
