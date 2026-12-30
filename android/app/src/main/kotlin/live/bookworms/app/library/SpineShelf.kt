package live.bookworms.app.library

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.floor
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Choice
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.PickMark
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.SpineFace
import live.bookworms.app.design.Theme
import live.bookworms.app.search.CatalogMoves
import live.bookworms.rules.Keepsake
import live.bookworms.rules.MissingBook
import live.bookworms.rules.SpineLayout
import live.bookworms.rules.Spines

internal val Between = 2.dp
internal val AtTheEnds = 4.dp

/** In a stack they lean together. */
internal val InStack = 1.dp
private const val MOST_IN_STACK = 12

/** Something that stands on a shelf of spines. */
internal sealed interface Piece {
    val key: String
    val wide: Dp

    data class Book(val placed: Placed.One, override val key: String, override val wide: Dp, val spine: SpineLayout) : Piece
    data class Pile(val placed: Placed.Stacked, override val key: String, override val wide: Dp, val spines: List<Pair<ShelfRow, SpineLayout>>) : Piece
    data class Gap(val book: MissingBook, override val key: String, override val wide: Dp, val spine: SpineLayout) : Piece

    /** [last]: after the shelf's last book, where it takes what's left of its row. */
    data class Keep(val keepsake: Keepsake, override val key: String, override val wide: Dp, val last: Boolean) : Piece {
        /** How wide its drawing is on a shelf this [tall]. */
        fun drawn(tall: Dp): Dp = minOf(wide, tall * TALL / 1.5f)

        companion object {
            /** Of the shelf's height: how tall it is, how wide between two books, and after the last from the least to the most. */
            const val TALL = 0.75f
            const val AMONG = 0.4f
            const val LEAST = 0.15f
            const val MOST = 0.5f
        }
    }
}

/** After a shelf's key, and before the number of a row on it. */
internal const val ROW = " spines "

/** A shelf's books row by row, each on its ledge. */
internal fun SectionView.spineRows(room: ShelfRoom): List<List<Piece>> {
    // The page's own width may have been cut to whole pixels.
    val across = room.wide - room.whole(AtTheEnds) * 2 - with(room.density) { 1.toDp() }
    val inStack = room.whole(InStack)
    fun piece(placed: Placed): Piece = when (placed) {
        is Placed.One -> spines.getValue(placed.standing.row.id).let { Piece.Book(placed, placed.key, room.wide(it), it) }
        is Placed.Stacked -> {
            var wide = -inStack
            val fit = placed.stack.rows.take(MOST_IN_STACK).map { it to spines.getValue(it.id) }.takeWhile { (_, spine) ->
                val with = wide + inStack + room.wide(spine)
                (with <= across).also { if (it) wide = with }
            }
            Piece.Pile(placed, placed.key, wide, fit)
        }
    }
    val pieces = stands.map {
        when (it) {
            is Stands.Book -> piece(it.placed)
            is Stands.Missing -> spines.getValue(it.book.id).let { spine -> Piece.Gap(it.book, it.key, maxOf(room.wide(spine), room.whole(room.tall * NARROWEST_GAP)), spine) }
            is Stands.Keep -> Piece.Keep(it.keepsake, it.key, room.whole(room.tall * if (it.last) Piece.Keep.LEAST else Piece.Keep.AMONG), it.last)
        }
    }
    return Spines.rows(pieces.map { it.wide.value.toDouble() }, across.value.toDouble(), room.whole(Between).value.toDouble()).map { row -> row.map(pieces::get).filled(across, room) }
}

/** With its last keepsakes as wide as what's left of the row lets them all be. */
private fun List<Piece>.filled(across: Dp, room: ShelfRoom): List<Piece> {
    val last = count { it is Piece.Keep && it.last }
    if (last == 0) return this
    val taken = sumOf { if (it is Piece.Keep && it.last) 0.0 else it.wide.value.toDouble() }.dp + room.whole(Between) * (size - 1)
    val each = with(room.density) { floor(((across - taken) / last).toPx()).toDp() }.coerceIn(room.whole(room.tall * Piece.Keep.LEAST), room.whole(room.tall * Piece.Keep.MOST))
    return map { if (it is Piece.Keep && it.last) it.copy(wide = each) else it }
}

/** It has a plus and words of its own. */
private const val NARROWEST_GAP = 0.16f

/** A section's books standing spine-out. A row is laid out at once, and only the rows on the screen. */
internal fun LazyGridScope.spineShelf(shelf: SectionView, room: ShelfRoom, moves: CatalogMoves, doors: ShelfDoors, picked: Set<String>?, tap: (Standing) -> Unit, enter: (StackView) -> Unit) {
    val rows = shelf.spineRows(room)
    items(rows.size, { shelf.key + ROW + it }, { GridItemSpan(maxLineSpan) }, { "spines" }) { i ->
        Column(Modifier.spinesBehind(rows, i, room).padding(top = room.back?.rise ?: 0.dp, bottom = if (room.back == null || i == rows.lastIndex) 22.dp else 0.dp)) {
            Row(Modifier.fillMaxWidth().height(room.tall).padding(horizontal = AtTheEnds), Arrangement.spacedBy(Between), Alignment.Bottom) {
                for (piece in rows[i]) key(piece.key) {
                    when (piece) {
                        is Piece.Book -> {
                            val standing = piece.placed.standing
                            val face = @Composable { SpineFace(piece.spine, room.palette(standing.row), room.tall) }
                            Spine(standing, piece.wide, face, picked?.contains(standing.row.id), Modifier.spot(Spot.On(shelf, piece.placed), gap = Between / 2, face = face), doors.place(shelf, standing.row)) { tap(standing) }
                        }
                        is Piece.Pile -> SpineStack(piece, room, picked?.let(piece.placed.stack::picked), Modifier.spot(Spot.On(shelf, piece.placed), gap = Between / 2)) { enter(piece.placed.stack) }
                        is Piece.Gap -> Box(Modifier.spot(Spot.On(shelf, stands = Stands.Missing(piece.book)), gap = Between / 2)) { MissingSpine(piece.book, piece.wide, room.tall * piece.spine.height.toFloat(), moves, enabled = picked == null, back = room.back) }
                        is Piece.Keep -> SpineKeepsake(piece, room, Modifier.spot(Spot.On(shelf, stands = Stands.Keep(piece.keepsake, piece.last)), gap = Between / 2), doors.keepsakes.takeIf { picked == null })
                    }
                }
            }
            if (room.face == null) Ledge() else Spacer(Modifier.height(ShelfFace.Thin))
        }
    }
}

@Composable
private fun Spine(standing: Standing, wide: Dp, face: @Composable () -> Unit, picked: Boolean?, modifier: Modifier, place: Choice?, tap: () -> Unit) = Held(standing.row.takeIf { picked == null }, modifier, place) { hold ->
    val mark = picked?.let(::ToggleableState)
    CoverTap(standing.says, tap, if (picked == false) Modifier.alpha(NotPicked) else Modifier, hold = hold, picked = mark) {
        Marked(mark, wide, face)
    }
}

/** The first of a stack's books, close together. */
@Composable
private fun SpineStack(pile: Piece.Pile, room: ShelfRoom, picked: ToggleableState?, modifier: Modifier, tap: () -> Unit) = HeldStack(pile.placed.stack.own.takeIf { picked == null }, modifier) { hold ->
    CoverTap(pile.placed.stack.named, tap, if (picked == ToggleableState.Off) Modifier.alpha(NotPicked) else Modifier, hold = hold, picked = picked) {
        Marked(picked, pile.wide) {
            Row(horizontalArrangement = Arrangement.spacedBy(InStack), verticalAlignment = Alignment.Bottom) { for ((row, spine) in pile.spines) SpineFace(spine, room.palette(row), room.tall) }
        }
    }
}

/** While you're picking: a mark at its head, no wider than it is, and an edge once it's picked. */
@Composable
private fun Marked(picked: ToggleableState?, wide: Dp, spines: @Composable () -> Unit) = Box(Modifier.width(wide), contentAlignment = Alignment.TopCenter) {
    spines()
    if (picked == null) return@Box
    if (picked != ToggleableState.Off) Spacer(Modifier.matchParentSize().border(2.dp, Theme.colors.accent, RoundedCornerShape(3.dp)))
    PickMark(picked, Modifier.padding(top = 5.dp).requiredSize(24.dp).scale(((wide - 3.dp) / 24.dp).coerceAtMost(1f)))
}

/** What a row of books stands on. It reaches a little past them. */
@Composable
private fun Ledge() {
    val top = Theme.colors.inkFaint
    val front = Theme.colors.lineStrong
    val foot = Theme.colors.line
    Spacer(
        Modifier.fillMaxWidth().height(11.dp).drawBehind {
            val past = 6.dp.toPx()
            val wide = size.width + 2 * past
            drawRect(front, Offset(-past, 0f), Size(wide, size.height))
            drawRect(top, Offset(-past, 0f), Size(wide, 2.dp.toPx()))
            drawRect(foot, Offset(-past, size.height - 1.dp.toPx()), Size(wide, 1.dp.toPx()))
        },
    )
}
