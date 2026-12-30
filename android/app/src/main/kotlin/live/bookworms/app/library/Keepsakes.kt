package live.bookworms.app.library

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.EdgeLabel
import live.bookworms.app.design.KeepsakeFace
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Keepsakes
import live.bookworms.rules.MissingBook
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.ShelfLook

/** One thing on a shelf, in the order they stand. */
sealed interface Stands {
    /** No two on a shelf have the same. */
    val key: String

    data class Book(val placed: Placed) : Stands { override val key get() = placed.key }
    data class Missing(val book: MissingBook) : Stands { override val key get() = "missing ${book.id}" }

    /** [last]: it stands after the shelf's last book. */
    data class Keep(val keepsake: Keepsake, val last: Boolean) : Stands { override val key get() = "keepsake ${keepsake.key}" }
}

/** The ids of what stands there in place of one book: one, all a stack's, or that of a book you don't have. */
internal val Stands.ids: List<String> get() = when (this) {
    is Stands.Book -> placed.run { if (this is Placed.Stacked) stack.rows.map { it.id.lowercase() } else listOf((this as Placed.One).standing.row.id.lowercase()) }
    is Stands.Missing -> listOf(book.id.lowercase())
    is Stands.Keep -> emptyList()
}

/** The shelves a keepsake can stand on: those with something on them. */
internal val LibraryView.holding: List<SectionView> get() = sections.filter { it.on.isNotEmpty() || it.missing.isNotEmpty() }

/** Your keepsakes among your books. They stand in your whole library, and nowhere in a list. */
internal fun LibraryView.withKeepsakes(look: ShelfLook): LibraryView {
    if (look.keepsakes.isEmpty() || layout == Layout.List || narrowed || shelf != null) return this
    val standing = holding.map { it.key }.zip(Keepsakes.standing(holding.map { it.key }, look.keepsakes, look.spots)).toMap()
    return copy(sections = sections.map { section -> standing[section.key]?.takeIf { it.isNotEmpty() }?.let { section.copy(gaps = Keepsakes.gaps(section.key, section.stands.map { it.ids }, it, look.spots)) } ?: section })
}

/** One [wide] that takes only the height it has, without the empty top of its drawing. */
@Composable
internal fun KeepsakeStanding(keepsake: Keepsake, wide: Dp, shadow: Boolean = false) = Box(Modifier.width(wide).height(wide * keepsake.tall.toFloat()), Alignment.BottomCenter) {
    KeepsakeFace(keepsake, Modifier.wrapContentHeight(Alignment.Bottom, unbounded = true).size(wide, wide * 1.5f), shadow)
}

/** A keepsake among covers: as much room as a cover takes, or less in a [row] of keepsakes alone, and its label on a board that has them. */
@Composable
internal fun KeepsakeTile(keepsake: Keepsake, room: ShelfRoom, row: CoverRow, modifier: Modifier, moves: KeepsakeMoves?) = KeepsakeTap(keepsake, moves, modifier, Modifier.fillMaxWidth()) {
    val wide = room.coverWide * Keepsakes.WIDE.toFloat()
    // In a short row the empty top of its drawing reaches above its place.
    Box(Modifier.fillMaxWidth().height(room.tall(row)), Alignment.BottomCenter) { KeepsakeFace(keepsake, Modifier.wrapContentHeight(Alignment.Bottom, unbounded = true).width(wide).height(wide * 1.5f), shadow = room.face == null) }
    val face = room.face
    if (face?.edge == ShelfEdge.Labels) EdgeLabel(ShelfLabel.keepsake(keepsake), face) else if (row.stand != null) Spacer(Modifier.height(room.under(row, 0.dp)))
}

/** The same among spines, where it's drawn smaller when there's little room. */
@Composable
internal fun SpineKeepsake(piece: Piece.Keep, room: ShelfRoom, modifier: Modifier, moves: KeepsakeMoves?) = KeepsakeTap(piece.keepsake, moves, modifier, Modifier.width(piece.wide).height(room.tall)) {
    KeepsakeFace(piece.keepsake, Modifier.fillMaxSize().padding(top = room.tall * (1 - Piece.Keep.TALL)))
}

/** A tap shows it up close, and holding it opens its menu. Without [moves] it only stands there. */
@Composable
private fun KeepsakeTap(keepsake: Keepsake, moves: KeepsakeMoves?, modifier: Modifier, size: Modifier, content: @Composable () -> Unit) = HeldFor(moves?.let { { it.choices(keepsake) } }, modifier) { hold ->
    CoverTap(keepsake.says, { moves?.open(keepsake) }, size, enabled = moves != null, hold = hold, tap = "Look closer") { content() }
}
