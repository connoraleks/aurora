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
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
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
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Choice
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.PickMark
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.Stars
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.search.CatalogMoves
import live.bookworms.rules.Bookcase
import live.bookworms.rules.Days
import live.bookworms.rules.Percent
import live.bookworms.rules.SecondLine
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.StackRef
import live.bookworms.rules.Words

/** Where a tap on a shelf leads. */
internal class ShelfDoors(
    val open: (bookId: String) -> Unit, val stack: (StackRef) -> Unit = {}, /** One while you're picking. */ val pick: (shelfIds: Set<String>) -> Unit = {}, val fold: (key: String) -> Unit = {},
    /** What your keepsakes do. */ val keepsakes: KeepsakeMoves? = null,
    /** What puts a book somewhere else on this shelf, where that can be done. */ val place: (SectionView, ShelfRow) -> Choice? = { _, _ -> null },
)

/** Every shelf with its books, as covers, as spines or as a list. Only what's on the screen is laid out. */
internal fun LazyGridScope.shelves(now: LibraryView, room: ShelfRoom, moves: CatalogMoves, doors: ShelfDoors) =
    // An open one has its name over all of it.
    shelves(now.sections, now.layout, room, moves, doors, now.picked, named = now.shelf == null, folds = now.folds)

/** While some are [picked], or none yet, a tap on a book picks it, and one on a stack all that's in it. */
internal fun LazyGridScope.shelves(sections: List<SectionView>, layout: Layout, room: ShelfRoom, moves: CatalogMoves, doors: ShelfDoors, picked: Set<String>? = null, named: Boolean = true, folds: Boolean = false) {
    val picking = picked != null
    val tap = { standing: Standing -> if (picking) doors.pick(setOf(standing.row.id)) else doors.open(standing.row.bookId) }
    val enter = { stack: StackView -> if (picking) doors.pick(stack.ids) else doors.stack(stack.ref) }
    for (shelf in sections) {
        if (named) item("shelf ${shelf.key}", { GridItemSpan(maxLineSpan) }, "shelf") { Box(Modifier.spot(Spot.On(shelf))) { ShelfName(shelf, if (folds) ({ doors.fold(shelf.key) }) else null) } }
        if (shelf.folded) continue
        // A book can stand on more than one shelf.
        val key = { placed: Placed -> "${shelf.key} ${placed.key}" }
        when (shelf.standsAs(layout)) {
            Layout.Spines -> spineShelf(shelf, room, moves, doors, picked, tap, enter)
            Layout.Covers -> {
                val rows = shelf.coverRows(room.columns)
                val under = room.wordsTall(shelf)
                itemsIndexed(shelf.stands, { _, it -> "${shelf.key} ${it.key}" }, contentType = { _, it -> it.kind }) { i, it ->
                    OnShelf(rows, i, room, under) {
                        when (it) {
                            is Stands.Book -> when (val on = it.placed) {
                                is Placed.One -> Tile(on.standing, picked?.contains(on.standing.row.id), room.face, under, Modifier.spot(Spot.On(shelf, on), isCover = true), doors.place(shelf, on.standing.row)) { tap(on.standing) }
                                is Placed.Stacked -> StackTile(on.stack, picked?.let(on.stack::picked), room.face, under, Modifier.spot(Spot.On(shelf, on), isCover = true)) { enter(on.stack) }
                            }
                            is Stands.Missing -> Box(Modifier.spot(Spot.On(shelf, stands = it), isCover = true)) { MissingTile(it.book, moves, enabled = !picking, room.face, room.back, under) }
                            is Stands.Keep -> KeepsakeTile(it.keepsake, room, rows[i / room.columns], Modifier.spot(Spot.On(shelf, stands = it), tall = room.tall(rows[i / room.columns])), doors.keepsakes.takeIf { !picking })
                        }
                    }
                }
            }
            Layout.List -> {
                val last = shelf.on.size + shelf.missing.size - 1
                itemsIndexed(shelf.on, { _, it -> key(it) }, { _, _ -> GridItemSpan(maxLineSpan) }, { _, it -> if (it is Placed.One) "row" else "stack row" }) { i, it ->
                    ListPart(i == 0, i == last) {
                        when (it) {
                            is Placed.One -> Line(it.standing, picked?.contains(it.standing.row.id), Modifier.spot(Spot.On(shelf, it)), doors.place(shelf, it.standing.row)) { tap(it.standing) }
                            is Placed.Stacked -> StackLine(it.stack, picked?.let(it.stack::picked), Modifier.spot(Spot.On(shelf, it))) { enter(it.stack) }
                        }
                    }
                }
                itemsIndexed(shelf.missing, { _, it -> "${shelf.key} missing ${it.id}" }, { _, _ -> GridItemSpan(maxLineSpan) }, { _, _ -> "missing row" }) { i, it ->
                    ListPart(first = false, last = shelf.on.size + i == last) { Box(Modifier.spot(Spot.On(shelf))) { MissingLine(it, moves, enabled = !picking) } }
                }
            }
        }
        items(shelf.elsewhere, { "${shelf.key} elsewhere ${it.ref}" }, { GridItemSpan(maxLineSpan) }, { "elsewhere" }) { Box(Modifier.spot(Spot.On(shelf))) { ElsewhereRow(it.words, enabled = !picking) { doors.stack(it.ref) } } }
    }
}

/** Things of one kind take each other's place as the page moves. */
private val Stands.kind: String get() = when (this) {
    is Stands.Book -> if (placed is Placed.One) "book" else "stack"
    is Stands.Missing -> "missing"
    is Stands.Keep -> "keepsake"
}

internal val Placed.key: String get() = when (this) {
    is Placed.One -> standing.row.id
    is Placed.Stacked -> "stack ${stack.ref}"
}

/** Leads to the stack that has the others of this shelf's books. */
@Composable
private fun ElsewhereRow(words: String, enabled: Boolean, open: () -> Unit) = Row(
    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(enabled = enabled, role = Role.Button, onClick = open).alpha(if (enabled) 1f else NotPicked).heightIn(min = 48.dp).padding(vertical = 6.dp),
    horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
) {
    TextIcon(R.drawable.stack, 18.dp, Theme.colors.inkMuted)
    Text(words, color = Theme.colors.inkMuted, style = Theme.footnote)
}

/** A shelf's name and how many stand on it. A tap [fold]s it, and opens it again. */
@Composable
internal fun ShelfName(shelf: SectionView, fold: (() -> Unit)? = null) = Column {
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

/** What stands under a book. The author is on the cover. */
private fun Standing.second() = loan?.let { SecondLine.Text(it.words) } ?: Bookcase.secondLine(row.status, row.percent, row.rating, row.book.authors.firstOrNull())

internal val SecondLine.says: String? get() = when (this) {
    is SecondLine.Progress -> Percent.text(percent)
    is SecondLine.Stars -> Words.formatStars(rating)
    is SecondLine.Text -> null
}

/** What TalkBack says of a book on its shelf. */
internal val Standing.says: String get() = listOfNotNull(row.named, place?.let { "book ${it.drop(1)}" }, year?.let { "read in $it" }, second().says ?: loan?.words).joinToString()

/** On the board under it. */
internal val Standing.label: ShelfLabel get() = loan ?: ShelfLabel.book(row.book.title, row.book.authors.firstOrNull(), row.status, row.percent, row.rating, place, year)

/** "#2 · 2025". */
private val Standing.note: String get() = listOfNotNull(place, year).joinToString(" · ")

/** A book on its shelf: its cover, and under it how far you are or your stars. */
@Composable
private fun Tile(standing: Standing, picked: Boolean?, face: ShelfFace?, under: Dp, modifier: Modifier, place: Choice?, tap: () -> Unit) {
    val row = standing.row
    CoverButton(row, standing.says, tap, modifier, picked = picked, place = place, onShelf = true) {
        if (face != null) return@CoverButton UnderCover(face, under, standing.label, null, CoverOf(row.book.title, row.coverUrl), overName = standing.loan != null) {
            if (standing.year != null) Note(standing.note)
            Stars(standing)
        }
        // Both don't fit beside what else stands under a book.
        if (standing.year != null) Text(standing.note, Modifier.padding(top = 6.dp), color = Theme.colors.inkMuted, style = Theme.footnote)
        Stars(standing, Modifier.heightIn(min = 36.dp).padding(top = if (standing.year == null) 6.dp else 2.dp))
    }
}

/** Which one it is and when you read it, on one line. It gets smaller where that's too narrow: a year without its end is another year. */
@Composable
internal fun Note(words: String) = BasicText(words, style = Theme.footnote.copy(color = Theme.colors.inkMuted), maxLines = 1, softWrap = false, autoSize = TextAutoSize.StepBased(7.sp, Theme.footnote.fontSize, 0.5.sp))

/** Its stars or how far you are, after its number where there's no year to say it with. */
@Composable
private fun Stars(standing: Standing, modifier: Modifier = Modifier) = Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    if (standing.year == null) standing.place?.let { Text(it, color = Theme.colors.inkMuted, maxLines = 1, style = Theme.footnote) }
    when (val second = standing.second()) {
        is SecondLine.Progress -> ProgressLine(second.percent, Modifier.weight(1f).padding(top = 3.dp))
        is SecondLine.Stars -> Stars(second.rating)
        is SecondLine.Text -> if (standing.loan != null) LoanWords(second.text)
    }
}

/** Who has a lent book, or whose it is, where that isn't on a shelf's edge. */
@Composable
internal fun LoanWords(words: String, modifier: Modifier = Modifier) = Text(words, modifier, color = Theme.colors.inkMuted, maxLines = if (Theme.largeText) 3 else 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)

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
private fun Line(standing: Standing, picked: Boolean?, modifier: Modifier, place: Choice?, tap: () -> Unit) = Held(standing.row.takeIf { picked == null }, modifier, place) { hold ->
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
                standing.loan != null -> LoanWords(standing.loan.words)
                second is SecondLine.Progress -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    ProgressLine(second.percent, Modifier.weight(1f, fill = false).widthIn(max = 280.dp))
                    Text(Percent.text(second.percent), color = Theme.colors.inkMuted, style = Theme.footnote)
                }
                second is SecondLine.Stars -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.semantics { contentDescription = Words.formatStars(second.rating) }) { Stars(second.rating, size = 14.dp) }
                    standing.year?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
                }
                row.status == "finished" && day != null -> Text("Finished ${Days.text(day, "MMM d, yyyy")}", color = Theme.colors.inkMuted, style = Theme.footnote)
            }
        }
        if (picked == null) MoreButton(row, place = place) else PickMark(ToggleableState(picked))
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
