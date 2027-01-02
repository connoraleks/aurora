package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import kotlin.math.floor
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.design.Beside
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.GoldStar
import live.bookworms.app.design.Hint
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.bleeds
import live.bookworms.app.design.board
import live.bookworms.app.design.emptyPlace
import live.bookworms.app.friends.Lit
import live.bookworms.app.friends.PageCover
import live.bookworms.app.library.KeepsakeStanding
import live.bookworms.rules.ClubTabs
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Mode
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Words

private val Inside = 18.dp

/** How large everything on a board is, from how [wide] the card is: three books and both keepsakes fit on the narrowest phone, [six] where there's room, and none is larger than suits a hand. */
private class RoomSizes(wide: Dp, six: Boolean) {
    private val size = { most: Dp, share: Float, ofSix: Float -> min(most, floor(wide.value * if (six) ofSix else share).dp) }

    val book = size(108.dp, 0.21f, 0.115f)
    val keepsake = size(52.dp, 0.11f, 0.065f)
    val gap = size(16.dp, 0.028f, 0.02f)
}

private const val ON_A_BOARD = 3
private val OneBoard = 600.dp

/**
 * What a club read together (ClubShelfCard on the iPhone): its books on a shelf with the latest first, a
 * keepsake at each end and a star on its favorite, and what there is to do with it.
 */
@Composable
internal fun ClubShelfCard(club: Club, doors: ClubDoors) = GlassPanel(Modifier.fillMaxWidth(), corner = 28.dp, padding = Inside) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        val name = @Composable { Text(ClubTabs.READ_TOGETHER, Modifier.semantics { heading(); contentDescription = "${Words.possessive(club.name)} room" }, style = Theme.display(20)) }
        if (club.finished.isEmpty()) name() else Beside(Modifier.fillMaxWidth()) {
            name()
            WayTo(Words.counted(club.finished.size, "book"), "Show every book the club read") { doors.books(club.id) }
        }
        Boards(club, club.room, doors.book)
        if (club.onShelf().isEmpty()) Hint("The first book the club finishes goes here.")
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (club.role.isAdmin) SmallPill("Add past books", { doors.past(club.id) }, icon = R.drawable.plus)
            if (club.role.isAdmin) SmallPill("Decorate", { doors.decorate(club.id) }, icon = R.drawable.palette, says = "Decorate the club room")
            SmallPill(TITLE, { doors.card(club.id) }, icon = R.drawable.library_card)
        }
    }
}

private fun Club.onShelf() = RoomLook.books(current?.book, finished.map { it.book }, finished.find { it.favorite }?.book?.id)

/** The club's shelf as it would be with this [look], to be looked at. */
@Composable
internal fun RoomSample(club: Club, look: RoomLook) = GlassPanel(Modifier.fillMaxWidth().clearAndSetSemantics {}, padding = Inside) { Boards(club, look, null) }

/** Three to a board, or all of them on one where there's room. Without a way to [open] them they're only looked at. */
@Composable
private fun Boards(club: Club, look: RoomLook, open: ((String) -> Unit)?) = BoxWithConstraints {
    val wide = maxWidth + Inside * 2
    val books = club.onShelf()
    val six = wide >= OneBoard && books.size > ON_A_BOARD
    val rows = if (six || books.isEmpty()) listOf(books) else books.chunked(ON_A_BOARD)
    val sizes = RoomSizes(wide, six)
    val its = { book: SpaceBook -> club.finished.find { it.book.id == book.id } }
    Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
        rows.forEachIndexed { at, row ->
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Board(look.shelf, sizes) {
                    End(look.keepsakes.getOrNull(0).takeIf { at == 0 }, sizes)
                    for (book in row) key(book.id) { Standing(book, its(book), sizes.book, open) }
                    if (row.isEmpty()) Spacer(Modifier.padding(bottom = 4.dp).size(sizes.book, sizes.book * 1.5f).emptyPlace())
                    End(look.keepsakes.getOrNull(1).takeIf { at == rows.lastIndex }, sizes)
                }
                Months(row.map { its(it)?.read?.text() }, sizes)
            }
        }
    }
}

/** An end of a board. An empty one still takes its room, so the books of both boards stand under each other. */
@Composable
private fun End(keepsake: Keepsake?, sizes: RoomSizes) {
    if (keepsake == null) Spacer(Modifier.width(sizes.keepsake)) else Box(Modifier.clearAndSetSemantics { contentDescription = keepsake.says }) { KeepsakeStanding(keepsake, sizes.keepsake) }
}

/** The cover says for TalkBack when the club read it, and that it's the favorite. */
@Composable
private fun Standing(book: SpaceBook, its: ClubBook?, wide: Dp, open: ((String) -> Unit)?) {
    val favorite = its?.favorite == true
    val lit = @Composable { Box {
        Lit(book, Modifier.width(wide))
        if (favorite) GoldStar(Modifier.align(Alignment.TopEnd).offset(8.dp, (-8).dp))
    } }
    if (open == null) lit() else PageCover(book, open, says = listOfNotNull(book.title, its?.read?.text(long = true), if (favorite) "Club favorite" else null).joinToString()) { lit() }
}

/** When the club read each, under it. Large text has no room for that: its Books page has it. */
@Composable
private fun Months(read: List<String?>, sizes: RoomSizes) {
    if (Theme.largeText || read.all { it == null }) return
    val most = Theme.footnote.fontSize
    Row(Modifier.fillMaxWidth().clearAndSetSemantics {}, Arrangement.spacedBy(sizes.gap, Alignment.CenterHorizontally)) {
        for (month in read) Box(Modifier.width(sizes.book), Alignment.Center) {
            if (month != null) BasicText(month, maxLines = 1, softWrap = false, autoSize = TextAutoSize.StepBased(most * 0.7f, most, 0.5.sp), style = Theme.footnote.copy(color = Theme.colors.inkMuted))
        }
    }
}

/** A lit shelf from one edge of its card to the other, with whatever stands on it in the middle. */
@Composable
private fun Board(style: ShelfStyle, sizes: RoomSizes, things: @Composable RowScope.() -> Unit) {
    val night = Theme.card.mode == Mode.Night
    Column(Modifier.bleeds(Inside).fillMaxWidth().drawBehind {
        lamp(night)
        style.board?.let { board(it, Rect(0f, size.height - Front.toPx(), size.width, size.height), night) }
    }) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(sizes.gap, Alignment.CenterHorizontally), Alignment.Bottom, things)
        Spacer(Modifier.height(Front))
    }
}

private val Front = 14.dp

/** The lamp over a shelf: candle-warm at night, daylight on Paper. */
private fun DrawScope.lamp(night: Boolean) {
    val light = if (night) Color(0xFFFFE8BE) else Color(0xFFFFF6E0)
    val at = Rect(0f, -40.dp.toPx(), size.width, size.height + 8.dp.toPx())
    // An ellipse as wide and tall as the shelf.
    scale(at.width / at.height, 1f, at.center) {
        drawRect(
            Brush.radialGradient(
                0f to light.copy(alpha = if (night) 0.4f else 0.95f), 0.55f to light.copy(alpha = if (night) 0.13f else 0.4f), 1f to light.copy(alpha = 0f),
                center = at.center, radius = at.height / 2,
            ),
            Offset(at.center.x - at.height / 2, at.top), Size(at.height, at.height),
        )
    }
}
