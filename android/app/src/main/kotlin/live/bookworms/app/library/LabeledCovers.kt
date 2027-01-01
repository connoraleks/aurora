package live.bookworms.app.library

import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Stars
import live.bookworms.app.design.Theme
import live.bookworms.rules.SecondLine
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.SpaceBook

/** A book on a shelf that isn't yours alone, with what the [label] on the shelf's edge says of it. It [glows] while you read it. */
internal data class LabeledBook(val book: SpaceBook, val label: ShelfLabel, val glows: Boolean) {
    val says get() = listOfNotNull(book.title, book.authors.firstOrNull(), label.second.let { it.says ?: (it as? SecondLine.Text)?.text }).joinToString()
}

/**
 * Covers on a shelf of the same look as your own bookcase (LabeledCover on the iPhone). [shelf] tells
 * them from the same book on another one. Holding one you have too offers what your own copy does.
 */
internal fun LazyGridScope.labeledCovers(shelf: String, books: List<LabeledBook>, room: ShelfRoom, open: (bookId: String) -> Unit) {
    val rows = books.map { Thing(glow = if (it.glows) CoverOf(it.book.title, it.book.coverUrl) else null) }.chunked(room.columns)
        .let { all -> all.mapIndexed { i, row -> CoverRow(row, all.getOrNull(i + 1), i == 0, i == all.lastIndex) } }
    val under = room.wordsTall(two = true)
    itemsIndexed(books, { _, it -> "$shelf ${it.book.id}" }, contentType = { _, _ -> "labeled" }) { i, it ->
        OnShelf(rows, i, room, under) {
            val book = it.book
            Held(book.id) { hold ->
                CoverTap(it.says, { open(book.id) }, hold = hold) {
                    BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, lit = true)
                    if (room.face == null) Second(it.label.second, Modifier.heightIn(min = 44.dp).padding(top = 6.dp))
                    else UnderCover(room.face, under, it.label, null, CoverOf(book.title, book.coverUrl)) { Second(it.label.second) }
                }
            }
        }
    }
}

/** On the page, where the shelf's edge has no room for it. */
@Composable
private fun Second(line: SecondLine, modifier: Modifier = Modifier) = when (line) {
    is SecondLine.Progress -> ProgressLine(line.percent, modifier.padding(top = 3.dp))
    is SecondLine.Stars -> Stars(line.rating, modifier)
    is SecondLine.Text -> Text(line.text, modifier, color = Theme.colors.inkMuted, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
}
