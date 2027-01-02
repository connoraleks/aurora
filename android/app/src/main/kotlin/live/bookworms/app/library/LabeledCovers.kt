package live.bookworms.app.library

import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Stars
import live.bookworms.app.design.Theme
import live.bookworms.rules.Mode
import live.bookworms.rules.SecondLine
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.SpaceBook

/**
 * A book on a shelf that isn't yours alone, with what the [label] on the shelf's edge says of it. It [glows] while you read it.
 * A [copy] somebody lends is "Ana's copy", and who has it matters more than its name. One that's [away] stands back a little.
 */
internal data class LabeledBook(val book: SpaceBook, val label: ShelfLabel, val glows: Boolean, val copy: String? = null, val away: Boolean = false, /** What tells it from the others on its shelf. */ val key: String = book.id) {
    val says get() = listOfNotNull(book.title, copy ?: book.authors.firstOrNull(), label.second.let { it.says ?: (it as? SecondLine.Text)?.text }).joinToString()
}

/**
 * Covers on a shelf of the same look as your own bookcase (LabeledCover on the iPhone). [shelf] tells
 * them from the same book on another one. Holding one offers what your own copy does, or how to get it.
 */
internal fun LazyGridScope.labeledCovers(shelf: String, books: List<LabeledBook>, room: ShelfRoom, open: (LabeledBook) -> Unit) {
    val rows = books.map { Thing(glow = if (it.glows) CoverOf(it.book.title, it.book.coverUrl) else null) }.chunked(room.columns)
        .let { all -> all.mapIndexed { i, row -> CoverRow(row, all.getOrNull(i + 1), i == 0, i == all.lastIndex) } }
    val under = if (books.any { it.copy != null }) room.loanTall else room.wordsTall(two = true)
    itemsIndexed(books, { _, it -> "$shelf ${it.key}" }, contentType = { _, _ -> "labeled" }) { i, it ->
        OnShelf(rows, i, room, under) {
            val book = it.book
            Held(book) { hold ->
                CoverTap(it.says, { open(it) }, hold = hold) {
                    BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, if (it.away) Modifier.alpha(if (Theme.colors.mode == Mode.Night) 0.5f else 0.7f) else Modifier, lit = true)
                    val words = @Composable { modifier: Modifier -> if (it.copy != null) LoanWords(it.label.words, modifier) else Second(it.label.second, modifier) }
                    if (room.face == null) words(Modifier.heightIn(min = 44.dp).padding(top = 6.dp))
                    else UnderCover(room.face, under, it.label, null, CoverOf(book.title, book.coverUrl), overName = it.copy != null) { words(Modifier) }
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
