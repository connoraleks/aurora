package live.bookworms.app.library

import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import kotlinx.serialization.json.add
import live.bookworms.app.design.BackPaint
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.Hold
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.Theme
import live.bookworms.app.design.color
import live.bookworms.app.design.emptyPlace
import live.bookworms.app.search.CatalogMoves
import live.bookworms.app.search.addingChoices
import live.bookworms.app.search.sharing
import live.bookworms.rules.AppTheme
import live.bookworms.rules.FoundBook
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import live.bookworms.rules.ShelfLabel

/** What a book of your series that you don't have can do. A problem is [say]d. */
@Composable
internal fun missingMoves(adding: Adding, open: (bookId: String) -> Unit, say: (String) -> Unit): CatalogMoves {
    val busy by adding.busy.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    return CatalogMoves(
        emptySet(), busy, copy = adding::copy,
        open = { book -> book.bookId?.let(open) },
        share = sharing(adding, say),
        put = { book, status, onto -> scope.launch { (adding.add(book, status, onto = onto) as? Outcome.Failed)?.let { say(it.words) } } },
    )
}

private val MissingBook.found get() = FoundBook(title, coverUrl = coverUrl, bookId = id, seriesPosition = position)
private val MissingBook.says get() = listOfNotNull(title, place?.let { "book $it" }, "not in your library").joinToString()
private val MissingBook.place get() = position?.let(Series::number)

/** Light, on any back a shelf can have. */
private val Lit = color(AppTheme.SHELF_INK)

@Composable
private fun place(back: BackPaint?, corner: Dp = 6.dp) = if (back == null) Modifier.emptyPlace(corner) else Modifier.emptyPlace(corner, Lit.copy(alpha = 0.62f), back.from)

/** Where a book of the series would stand (MissingSeriesTile on the iPhone). It opens its page, and "+ Add" puts it on Want to read from here. */
@Composable
internal fun MissingTile(book: MissingBook, moves: CatalogMoves, enabled: Boolean, face: ShelfFace?, back: BackPaint?, under: Dp) = Box(Modifier.alpha(if (enabled) 1f else NotPicked)) {
    var menu by remember { mutableStateOf(false) }
    val found = book.found
    val busy = found.key in moves.busy
    val ink = if (back == null) Theme.colors.inkMuted else Lit.copy(alpha = 0.88f)
    CoverTap(book.says, { moves.open(found) }, enabled = enabled && !busy, hold = Hold("More ways to add") { menu = true }) {
        Column(
            Modifier.fillMaxWidth().aspectRatio(2f / 3).then(place(back)).padding(start = 8.dp, end = 8.dp, top = 12.dp, bottom = 48.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically), horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            book.place?.let { Text("#$it", color = ink, style = Theme.footnote) }
            Text(book.title, Modifier.weight(1f, fill = false), color = ink, maxLines = 3, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center, style = Theme.footnote)
        }
        if (face != null) return@CoverTap UnderCover(face, under, ShelfLabel.missing(book.title, book.position), null, null) {}
        Text("Not in your library", Modifier.heightIn(min = 36.dp).padding(top = 6.dp, bottom = 6.dp), color = Theme.colors.inkMuted, style = Theme.footnote)
    }
    // At the foot of the place, whatever is written under it.
    if (enabled) Box(Modifier.fillMaxWidth().aspectRatio(2f / 3), contentAlignment = Alignment.BottomCenter) { AddMissing(found, moves, Modifier.fillMaxWidth(), if (back == null) Theme.colors.ink else Lit) }
    ChoiceMenu(menu, { menu = false }, addingChoices(found, moves))
}

/** The same among spines: a place as thick as one, with the title down it. Holding it offers to add it, and so does its page. */
@Composable
internal fun MissingSpine(book: MissingBook, wide: Dp, tall: Dp, moves: CatalogMoves, enabled: Boolean = true, back: BackPaint? = null) = Box(Modifier.alpha(if (enabled) 1f else NotPicked)) {
    var menu by remember { mutableStateOf(false) }
    val found = book.found
    val ink = if (back == null) Theme.colors.inkMuted else Lit.copy(alpha = 0.88f)
    CoverTap(book.says, { moves.open(found) }, enabled = enabled && found.key !in moves.busy, hold = Hold("More ways to add") { menu = true }) {
        Column(Modifier.size(wide, tall).then(place(back, corner = 2.dp)).padding(top = 6.dp, bottom = 8.dp), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
            // As large as its place, whatever the phone's text.
            val size = with(LocalDensity.current) { 12.dp.toSp() }
            Text("+", color = ink, style = Theme.footnote.copy(fontSize = size * 1.25f, lineHeight = size * 1.25f, fontWeight = FontWeight.SemiBold))
            Text(book.title, Modifier.weight(1f).downward(), color = ink, maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center, style = Theme.footnote.copy(fontSize = size, lineHeight = size * 1.2f))
        }
    }
    ChoiceMenu(menu, { menu = false }, addingChoices(found, moves))
}

/** Turned, to be read from the top down. */
private fun Modifier.downward() = layout { words, room ->
    val laid = words.measure(Constraints(minWidth = if (room.hasBoundedHeight) room.maxHeight else 0, maxWidth = room.maxHeight))
    layout(laid.height, laid.width) { laid.placeWithLayer((laid.height - laid.width) / 2, (laid.width - laid.height) / 2) { rotationZ = 90f } }
}

/** The same in a list. */
@Composable
internal fun MissingLine(book: MissingBook, moves: CatalogMoves, enabled: Boolean = true) = Row(Modifier.alpha(if (enabled) 1f else NotPicked), verticalAlignment = Alignment.CenterVertically) {
    var menu by remember { mutableStateOf(false) }
    val found = book.found
    Box(Modifier.weight(1f)) {
        Box(
            Modifier.fillMaxWidth()
                .combinedClickable(enabled = enabled && found.key !in moves.busy, role = Role.Button, onLongClickLabel = "More ways to add", onLongClick = { menu = true }) { moves.open(found) }
                .heightIn(min = 56.dp).padding(start = 14.dp, top = 8.dp, bottom = 8.dp),
            contentAlignment = Alignment.CenterStart,
        ) { Text("${book.place?.let { "#$it " }.orEmpty()}${book.title}", color = Theme.colors.inkMuted, maxLines = if (Theme.largeText) 5 else 2, overflow = TextOverflow.Ellipsis, style = Theme.callout) }
        ChoiceMenu(menu, { menu = false }, addingChoices(found, moves))
    }
    if (enabled) AddMissing(found, moves)
}

@Composable
private fun AddMissing(book: FoundBook, moves: CatalogMoves, modifier: Modifier = Modifier, ink: Color = Theme.colors.ink) {
    val busy = book.key in moves.busy
    Box(
        modifier.clip(RoundedCornerShape(6.dp)).clickable(enabled = !busy, role = Role.Button) { moves.add(book, "want_to_read") }
            .semantics { contentDescription = "Add ${book.title}" }.defaultMinSize(48.dp, 48.dp).padding(horizontal = 14.dp),
        contentAlignment = Alignment.Center,
    ) { Text("+ Add", Modifier.clearAndSetSemantics {}.alpha(if (busy) 0.7f else 1f), color = ink, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold)) }
}
