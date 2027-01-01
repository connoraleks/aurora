package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.R
import live.bookworms.app.data.FreeBook
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.library.FinderField
import live.bookworms.app.library.FoundRow
import live.bookworms.app.search.Looking
import live.bookworms.app.usage.CountEmpty
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.SearchKind

/**
 * "Add a free book" to the club's library (AddFreeBookSheet on the iPhone): a search of the books
 * the free libraries have, with a few classics to start from. It stays open, for one more.
 */
@Composable
internal fun AddFreeBookSheet(library: ClubLibraryModel, known: KnownLibrary, close: () -> Unit) {
    val finder = viewModel(key = "free books of ${library.clubId}") { FreeBooksModel(library) }
    val now by finder.now.collectAsStateWithLifecycle()
    val text = rememberTextFieldState()
    val typed = text.text.trim().toString()
    val scroll = rememberScrollState()
    LaunchedEffect(typed) { finder.look(typed) }
    val nothing = now.isSearch && now.are == Looking.Done && now.books.isEmpty()
    CountEmpty(SearchKind.Book, nothing)
    val there = known.free.orEmpty().mapTo(HashSet()) { it.book.id }
    AppSheet("Add a free book", {
        finder.left()
        close()
    }, scroll = scroll, way = "Close", full = true) {
        FinderField(text, "Title or author", "Search for a free book", scroll, finder::again)
        val books = @Composable { Lines(now.books, { it.key }) { FreeRow(it, now, it.inLibrary || it.bookId in there, finder::add) } }
        if (now.books.isNotEmpty()) if (now.isSearch) GlassPanel { books() } else TitledCard("Try one of these") { books() }
        now.why?.let { why ->
            Hint(why)
            SmallPill("Try again", finder::again)
        }
        if (nothing) EmptyNote("No free edition found", "Try fewer words, or the original title.")
        if (now.are == Looking.Loading && now.books.isEmpty()) Waiting("Looking for free books")
        SmallPrint(ClubLibrary.ADD_NOTE)
    }
}

/** Why it can't be added stands under it. */
@Composable
private fun FreeRow(book: FreeBook, now: FreeNow, there: Boolean, add: (FreeBook) -> Unit) = FormPart(wrong = now.refused[book.key]) {
    FoundRow(book.title, book.authors, book.coverUrl, listOf(book.authors.joinToString(), book.editions.text), null) {
        val busy = book.key in now.busy
        if (book.key in now.added || there) InTheLibrary()
        else SmallPill(if (busy) "Adding…" else "Add", { add(book) }, says = if (busy) "Adding ${book.title}" else "Add ${book.title}", enabled = !busy)
    }
}

@Composable
private fun InTheLibrary() = Row(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
    TextIcon(R.drawable.check, 16.dp, Theme.colors.success)
    Text("In the library", color = Theme.colors.inkMuted, style = Theme.footnote)
}
