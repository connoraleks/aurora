package live.bookworms.app.shelves

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.clubs.Ending
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Hold
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/**
 * A book on a shelf's page, whoever's it is (ShelfBookRow on the iPhone): its [number] on a numbered one, and
 * why it's there. It opens, and can be held. More goes [under] that, and what can be done with it at the [end].
 */
@Composable
internal fun ShelfBookRow(entry: SharedShelf.Entry, number: Int?, covers: Boolean, open: () -> Unit, modifier: Modifier = Modifier, hold: Hold? = null, under: (@Composable () -> Unit)? = null, end: (@Composable () -> Unit)? = null) = Ending(end) { line ->
    val book = entry.book
    Row(line.then(modifier).padding(vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        if (number != null) Text("$number", Modifier.widthIn(min = 24.dp).clearAndSetSemantics { contentDescription = "Number $number" }, color = Theme.colors.accent, style = Theme.display(20).copy(fontFeatureSettings = "tnum"))
        // The words beside it lead to the same page.
        Box(Modifier.clearAndSetSemantics {}.combinedClickable(onLongClick = hold?.act, onClick = open)) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(40.dp), small = true) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).combinedClickable(role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act, onClick = open).heightIn(min = 48.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(book.title, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                if (book.authors.isNotEmpty()) Text(book.authors.joinToString(), color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
            }
            entry.note?.let { Text(WordFilter.shown(it, covers), color = Theme.colors.inkMuted, style = Theme.callout) }
            entry.suggestedBy?.let { Text("Suggested by ${Words.firstName(it.displayName)}", color = Theme.colors.inkMuted, style = Theme.footnote) }
            under?.invoke()
        }
    }
}

/** Where a book of somebody else's shelf stands in your own library. */
@Composable
internal fun ShelfMark(mine: SharedShelf.Mine) {
    val read = mine.status == "finished"
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        if (read) TextIcon(R.drawable.check, 16.dp, Theme.colors.accent)
        Text(SharedShelves.mark(mine).orEmpty(), color = if (read) Theme.colors.accent else Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = if (read || mine.status == "reading") FontWeight.SemiBold else FontWeight.Normal))
    }
}
