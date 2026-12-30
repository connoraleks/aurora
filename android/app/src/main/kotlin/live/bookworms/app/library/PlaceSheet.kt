package live.bookworms.app.library

import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import java.io.Serializable
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.rememberSaving
import live.bookworms.rules.Words

/** The book a [PlaceSheet] is open for, and the section it stands in. */
internal data class Placing(val section: String, val shelfId: String) : Serializable

/** This many stand in the sheet at once. */
private const val MOST = 60

/** One a book can come before. */
private class Before(val id: String, val title: String, val about: String, val first: ShelfRow, val row: ShelfRow?)

/**
 * Puts a book of yours somewhere else in an order you made, for who doesn't drag. It lists what
 * stands in its [section], and [put]s it before the one that's picked, or at the end.
 */
@Composable
internal fun PlaceSheet(row: ShelfRow, section: SectionView, notes: Notes, put: suspend (before: String?) -> Outcome, close: () -> Unit) {
    val saving = rememberSaving("place ${section.key} ${row.id}")
    val typed = rememberTextFieldState()
    fun pick(before: String?) = saving.run { put(before) }
    AppSheet("Move “${row.book.title}”", {
        saving.left { notes.show(it) }
        close()
    }, done = saving.done(unsaved = false)) {
        val all = section.on.map { placed ->
            when (placed) {
                is Placed.One -> placed.standing.row.let { Before(it.id, it.book.title, it.book.authors.joinToString(), it, it) }
                // It stands where the first of its books does.
                is Placed.Stacked -> placed.stack.run { Before(section.books.first { it.row.id in ids }.row.id, name, "Stack of ${Words.counted(rows.size, "book")}", rows.first(), null) }
            }
        }
        val now = all.indexOfFirst { it.row?.id == row.id }
        val others = all.filterNot { it.row?.id == row.id }
        FormPart("Pick the one it should come before.", (saving.answer as? Outcome.Failed)?.words) {}
        val words = typed.text.trim().toString()
        if (others.size > MOST) GlassField(typed, "Search this shelf", keyboard = KeyboardOptions(imeAction = ImeAction.Search))
        val found = others.filter { words.isEmpty() || it.title.contains(words, ignoreCase = true) || it.about.contains(words, ignoreCase = true) }
        if (found.isEmpty()) Hint("No matches on this shelf.")
        Lines(found.take(MOST), { it.id }) { one ->
            OpenRow(one.title, listOf(one.about), { pick(one.id) }, enabled = !saving.busy, strong = HERE.takeIf { all.getOrNull(now + 1) === one }, chevron = false) {
                BookCover(one.first.book.title, one.first.book.authors.firstOrNull(), one.first.coverUrl, Modifier.width(36.dp).clearAndSetSemantics {}, small = true)
            }
        }
        if (found.size > MOST) Hint("Type a title or an author to find the others.")
        RowDivider()
        OpenRow("At the end", emptyList(), { pick(null) }, enabled = !saving.busy, strong = HERE.takeIf { now == all.lastIndex }, chevron = false)
    }
}

private const val HERE = "It's here now"
