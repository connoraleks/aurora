package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.R
import live.bookworms.app.design.Arranged
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.key
import live.bookworms.app.search.authors
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.TopBooks


/** Eight books at most, in your order (the favorites editor on the iPhone). They needn't be in your library. */
@Composable
internal fun TopStep(parts: PageParts, close: () -> Unit) {
    val scroll = rememberScrollState()
    val finding = viewModel(key = "top step") { FindingFavorites(parts.catalog) }
    var open by rememberSaveable { mutableStateOf(false) }
    StepSheet(PageStep.Top, parts.your, parts.notes, {
        finding.left()
        close()
    }, scroll, waits = finding.coming.isNotEmpty()) { page ->
        val top = page.now.top
        val full = top.size >= TopBooks.MOST
        fun remove(id: String) = page.change { now -> now.copy(top = now.top.filter { it.id != id }) }
        FormPart(if (full) "That's all eight. Remove one to swap it out." else "Up to 8 all-time favorites. Drag the handles to put them in order. People who can see your library see them.", page.wrong) {
            if (top.isNotEmpty()) {
                val byId = top.associateBy { it.id }
                GlassPanel(padding = 0.dp) {
                    Arranged(
                        { page.now.top.map { it.id } }, { byId[it]?.title.orEmpty() }, scroll, { order -> page.change { now -> now.copy(top = now.top.sortedBy { order.indexOf(it.id) }) } },
                        end = { id -> TakeOff("Remove ${byId[id]?.title}", page.still) { remove(id) } },
                    ) { at, id -> byId[id]?.let { Favorite(at + 1, it) } }
                }
            }
            for (title in finding.coming.values) Waiting("Adding $title")
            if (!full) SmallPill("Add a book", { open = true }, icon = R.drawable.plus, enabled = page.still)
        }
        FindFavorites(finding, parts, top, open, { to -> page.change { it.copy(top = to(it.top)) } }) { open = false }
    }
}

@Composable
private fun Favorite(number: Int, book: SpaceBook) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
    Text("$number", Modifier.widthIn(min = 16.dp), color = Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
    BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(32.dp).clearAndSetSemantics {}, small = true)
    Text(book.title, maxLines = if (Theme.largeText) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis)
}
