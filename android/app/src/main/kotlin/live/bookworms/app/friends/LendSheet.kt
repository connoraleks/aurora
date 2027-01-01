package live.bookworms.app.friends

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.rules.SpaceBook

/** How a book of yours is lent, over whatever it was held on. */
@Composable
internal fun LendSheet(row: ShelfRow, lending: LendingHere, private: Boolean, close: () -> Unit) {
    val saving = rememberSaving("lend from menu ${row.id}")
    var unsaved by remember { mutableStateOf(false) }
    LaunchedEffect(lending.store) { lending.store.load() }
    AppSheet("Lend this copy", {
        saving.left(lending.store.notes::show)
        close()
    }, unsaved = unsaved) {
        BesideCover(SpaceBook(row.bookId, row.book.title, row.book.authors, row.coverUrl), 56.dp) {
            Text(row.book.title, style = Theme.display(20))
            row.book.authors.firstOrNull()?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.callout) }
        }
        GlassPanel(Modifier.fillMaxWidth()) { LendContent(row.id, lending, private, saving) { unsaved = it } }
    }
}
