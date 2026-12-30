package live.bookworms.app.library

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.PickMark
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Stars
import live.bookworms.app.design.Theme
import live.bookworms.app.search.CatalogMoves
import live.bookworms.rules.Bookcase
import live.bookworms.rules.Days
import live.bookworms.rules.Percent
import live.bookworms.rules.SecondLine
import live.bookworms.rules.Words

/** Every shelf with its books, as covers or as a list. Only what's on the screen is laid out. While you're picking books a tap [pick]s one. */
internal fun LazyGridScope.shelves(now: LibraryView, fold: (key: String) -> Unit, moves: CatalogMoves, pick: (shelfId: String) -> Unit, open: (bookId: String) -> Unit) {
    val picking = now.picked != null
    val picked = { standing: Standing -> now.picked?.let { standing.row.id in it } }
    val tap = { standing: Standing -> if (picking) pick(standing.row.id) else open(standing.row.bookId) }
    for (shelf in now.sections) {
        // An open one has its name over all of it.
        if (now.shelf == null) item("shelf ${shelf.key}", { GridItemSpan(maxLineSpan) }, "shelf") { ShelfName(shelf, if (now.folds) ({ fold(shelf.key) }) else null) }
        if (shelf.folded) continue
        // A book can stand on more than one shelf.
        val key = { standing: Standing -> "${shelf.key} ${standing.row.id}" }
        when (now.layout) {
            Layout.Covers -> {
                items(shelf.books, key, contentType = { "book" }) { Tile(it, picked(it)) { tap(it) } }
                items(shelf.missing, { "${shelf.key} missing ${it.id}" }, contentType = { "missing" }) { MissingTile(it, moves, enabled = !picking) }
            }
            Layout.List -> {
                val last = shelf.books.size + shelf.missing.size - 1
                itemsIndexed(shelf.books, { _, it -> key(it) }, { _, _ -> GridItemSpan(maxLineSpan) }, { _, _ -> "row" }) { i, it ->
                    ListPart(i == 0, i == last) { Line(it, picked(it)) { tap(it) } }
                }
                itemsIndexed(shelf.missing, { _, it -> "${shelf.key} missing ${it.id}" }, { _, _ -> GridItemSpan(maxLineSpan) }, { _, _ -> "missing row" }) { i, it ->
                    ListPart(first = false, last = shelf.books.size + i == last) { MissingLine(it, moves, enabled = !picking) }
                }
            }
        }
    }
}

/** A shelf's name and how many stand on it. A tap [fold]s it, and opens it again. */
@Composable
private fun ShelfName(shelf: SectionView, fold: (() -> Unit)?) = Column {
    Row(
        Modifier.fillMaxWidth().padding(top = 6.dp).clip(RoundedCornerShape(12.dp))
            .then(if (fold == null) Modifier else Modifier.clickable(onClickLabel = if (shelf.folded) "Show its books" else "Hide its books", role = Role.Button, onClick = fold))
            .semantics(mergeDescendants = true) {
                heading()
                if (fold != null) stateDescription = if (shelf.folded) "Collapsed" else "Expanded"
            }
            .heightIn(min = 48.dp).padding(vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(shelf.title, Modifier.weight(1f, fill = false), style = Theme.display(22))
            if (fold != null) Chevron(open = !shelf.folded)
        }
        if (shelf.summary == null) Text(shelf.count, color = Theme.colors.inkMuted, style = Theme.callout)
    }
    shelf.summary?.let { Text(it, Modifier.padding(bottom = 10.dp), color = Theme.colors.inkMuted, style = Theme.callout) }
    if (shelf.folded) RowDivider(Modifier.padding(bottom = 8.dp)) else Spacer(Modifier.height(4.dp))
}

/** What stands under a book, and what TalkBack says of it. The author is on the cover. */
private fun Standing.second() = Bookcase.secondLine(row.status, row.percent, row.rating, row.book.authors.firstOrNull())

private val SecondLine.says: String? get() = when (this) {
    is SecondLine.Progress -> Percent.text(percent)
    is SecondLine.Stars -> Words.formatStars(rating)
    is SecondLine.Text -> null
}

/** A book on its shelf: its cover, and under it how far you are or your stars. */
@Composable
private fun Tile(standing: Standing, picked: Boolean?, tap: () -> Unit) {
    val row = standing.row
    val second = standing.second()
    CoverButton(row, listOfNotNull(row.named, standing.place?.let { "book ${it.drop(1)}" }, second.says).joinToString(), tap, picked = picked) {
        Row(Modifier.fillMaxWidth().heightIn(min = 36.dp).padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            standing.place?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
            when (second) {
                is SecondLine.Progress -> ProgressLine(second.percent, Modifier.weight(1f).padding(top = 3.dp))
                is SecondLine.Stars -> Stars(second.rating)
                is SecondLine.Text -> {}
            }
        }
    }
}

/** The books of a shelf's list stand on one card. */
@Composable
private fun ListPart(first: Boolean, last: Boolean, content: @Composable () -> Unit) = OnCard {
    Column(Modifier.fillMaxWidth().padding(bottom = if (last) 18.dp else 0.dp).cardPart(first, last)) {
        content()
        if (!last) RowDivider(Modifier.padding(horizontal = 14.dp))
    }
}

/** A book as a line of a list. */
@Composable
private fun Line(standing: Standing, picked: Boolean?, tap: () -> Unit) = Held(standing.row.takeIf { picked == null }) { hold ->
    val row = standing.row
    val large = Theme.largeText
    Row(
        Modifier.fillMaxWidth()
            .then(if (picked == null) Modifier.combinedClickable(role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act, onClick = tap) else Modifier.toggleable(picked, role = Role.Checkbox) { tap() }.alpha(if (picked) 1f else NotPicked))
            .padding(start = 14.dp, end = if (hold == null) 14.dp else 2.dp, top = 10.dp, bottom = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(44.dp).clearAndSetSemantics {}) { BookCover(row.book.title, row.book.authors.firstOrNull(), row.coverUrl, small = true) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("${standing.place?.let { "$it " }.orEmpty()}${row.book.title}", color = Theme.colors.ink, maxLines = if (large) 5 else 2, overflow = TextOverflow.Ellipsis, style = Theme.display(17))
            if (row.book.authors.isNotEmpty()) Text(row.book.authors.joinToString(), color = Theme.colors.inkMuted, maxLines = if (large) 3 else 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
            val second = standing.second()
            val day = row.finishedOn
            when {
                second is SecondLine.Progress -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    ProgressLine(second.percent, Modifier.weight(1f, fill = false).widthIn(max = 280.dp))
                    Text(Percent.text(second.percent), color = Theme.colors.inkMuted, style = Theme.footnote)
                }
                second is SecondLine.Stars -> Box(Modifier.semantics { contentDescription = Words.formatStars(second.rating) }) { Stars(second.rating, size = 14.dp) }
                row.status == "finished" && day != null -> Text("Finished ${Days.text(day, "MMM d, yyyy")}", color = Theme.colors.inkMuted, style = Theme.footnote)
            }
        }
        if (picked == null) MoreButton(row) else PickMark(picked)
    }
}

/** One card in parts that are laid out one by one: only the [first] has its upper corners, and the [last] its lower ones. */
@Composable
private fun Modifier.cardPart(first: Boolean, last: Boolean): Modifier {
    val corner = 24.dp
    val shape = RoundedCornerShape(if (first) corner else 0.dp, if (first) corner else 0.dp, if (last) corner else 0.dp, if (last) corner else 0.dp)
    val surface = Theme.card.surface
    val edge = Theme.card.line
    return clip(shape).background(surface).drawBehind {
        // The whole card's edge, reaching past this part where the card goes on.
        val by = 0.5.dp.toPx()
        val over = corner.toPx() * 2
        val top = if (first) by else -over
        val bottom = if (last) size.height - by else size.height + over
        drawRoundRect(edge, Offset(by, top), Size(size.width - 2 * by, bottom - top), CornerRadius(corner.toPx() - by), Stroke(1.dp.toPx()))
    }
}
