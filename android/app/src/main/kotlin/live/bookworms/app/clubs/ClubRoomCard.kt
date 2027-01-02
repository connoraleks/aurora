package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import kotlin.math.floor
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.bleeds
import live.bookworms.app.design.board
import live.bookworms.app.design.emptyPlace
import live.bookworms.app.design.pictureFrame
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.friends.Lit
import live.bookworms.app.friends.PageCover
import live.bookworms.app.library.KeepsakeStanding
import live.bookworms.rules.Mode
import live.bookworms.rules.Portraits
import live.bookworms.rules.Quest
import live.bookworms.rules.RoomBooks
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Words

private val Inside = 18.dp

/** How large everything on the room's shelves is, from how [wide] the card is: all of it fits on one board on the narrowest phone, and none is larger than suits a hand. */
private class RoomSizes(wide: Dp) {
    private val size = { most: Dp, share: Float -> min(most, floor(wide.value * share).dp) }

    /** The book the club finished last. */
    val lit = size(112.dp, 0.275f)
    val side = size(72.dp, 0.175f)

    /** Where a book would stand. */
    val empty = size(88.dp, 0.215f)
    val keepsake = size(52.dp, 0.129f)
    val seal = size(54.dp, 0.139f)
    val frame = size(52.dp, 0.134f)
    val gap = size(12.dp, 0.024f)
}

/**
 * A club's room (ClubRoomCard on the iPhone): on the top shelf the book it finished last with two
 * more beside it and a keepsake at each end, and under it two seals it earned and its members' portraits, with what there is to do with it.
 */
@Composable
internal fun ClubRoomCard(club: Club, quests: List<Quest>?, doors: ClubDoors) = GlassPanel(Modifier.fillMaxWidth(), padding = Inside) {
    BoxWithConstraints {
        val sizes = RoomSizes(maxWidth + Inside * 2)
        val books = club.onShelf()
        val seals = quests.orEmpty().filter { it.earned }.take(Portraits.SEALS)
        val hang = Portraits.of(club.members, seals.size)
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text("Club room", Modifier.semantics { heading(); contentDescription = "${Words.possessive(club.name)} room" }, style = Theme.display(20))
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                TopShelf(club.room, books, sizes, doors.book)
                club.finished.find { it.book.id == books.last?.id }?.let { last -> BookLine("The club finished", last.book, "Open the discussion") { doors.talk(club.id, last.id) } } ?: Hint("The first book the club finishes goes here.")
            }
            Board(club.room.shelf, sizes) {
                for (quest in seals) Seal(quest, sizes.seal)
                for (member in hang.members) {
                    val open = member.person?.let { { doors.person(it.username) } }
                    Framed(sizes, member.name, open) { Avatar(member.person?.avatarUrl, member.name, Modifier.fillMaxSize(), framed = true) }
                }
                if (hang.more > 0) Framed(sizes, "${Words.formatCount(hang.more)} more members", { doors.people(club.id) }) {
                    Box(Modifier.fillMaxSize().background(Theme.card.surfaceRaised), contentAlignment = Alignment.Center) {
                        // A share of the frame, so it doesn't grow with the phone's text.
                        val words = "+${Words.formatCount(hang.more)}"
                        val size = with(LocalDensity.current) { (sizes.frame * (1.1f / (words.length + 1)).coerceAtMost(0.32f)).toSp() }
                        Text(words, color = Theme.colors.ink, maxLines = 1, softWrap = false, style = Theme.body.copy(fontWeight = FontWeight.SemiBold, fontSize = size))
                    }
                }
            }
            club.description?.let { Hint(it) }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                if (club.role.isAdmin) SmallPill("Decorate", { doors.decorate(club.id) }, icon = R.drawable.palette, says = "Decorate the club room")
                if (club.role.isAdmin) SmallPill("Add past books", { doors.past(club.id) }, icon = R.drawable.plus)
                SmallPill(TITLE, { doors.card(club.id) }, icon = R.drawable.library_card)
            }
        }
    }
}

private fun Club.onShelf() = RoomBooks.of(current?.book, finished.map { it.book }, finished.find { it.favorite }?.book?.id)

/** The room's first shelf as it would be with this [look], to be looked at. */
@Composable
internal fun RoomSample(club: Club, look: RoomLook) = GlassPanel(Modifier.fillMaxWidth().clearAndSetSemantics {}, padding = Inside) {
    BoxWithConstraints { TopShelf(look, club.onShelf(), RoomSizes(maxWidth + Inside * 2), null) }
}

@Composable
private fun TopShelf(look: RoomLook, books: RoomBooks, sizes: RoomSizes, open: ((String) -> Unit)?) = Board(look.shelf, sizes) {
    val end = @Composable { at: Int ->
        // An empty end still takes its room, so the books stay in the middle.
        val keepsake = look.keepsakes.getOrNull(at)
        if (keepsake == null) Spacer(Modifier.width(sizes.keepsake)) else Box(Modifier.clearAndSetSemantics { contentDescription = keepsake.says }) { KeepsakeStanding(keepsake, sizes.keepsake) }
    }
    end(0)
    books.last?.let { Standing(it, sizes.lit, open) }
    for (book in books.others) Standing(book, sizes.side, open)
    if (books.isEmpty) Spacer(Modifier.padding(bottom = 4.dp).size(sizes.empty, sizes.empty * 1.5f).emptyPlace())
    end(1)
}

/** One that leads nowhere is only looked at. */
@Composable
private fun Standing(book: SpaceBook, wide: Dp, open: ((String) -> Unit)?) {
    val lit = @Composable { Lit(book, Modifier.width(wide)) }
    if (open == null) lit() else PageCover(book, open) { lit() }
}

/** A picture in a gold frame. Who isn't there anymore has nowhere to [open]. */
@Composable
private fun Framed(sizes: RoomSizes, says: String, open: (() -> Unit)?, content: @Composable () -> Unit) = Box(
    Modifier.size(sizes.frame, sizes.frame * 1.1f).then(if (open == null) Modifier else Modifier.clickable(role = Role.Button, onClick = open)).clearAndSetSemantics {
        contentDescription = says
        if (open != null) {
            role = Role.Button
            onClick { open(); true }
        }
    }.pictureFrame(),
) { content() }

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

/** A line about a [book] that leads to it, or to what it [says], its title standing out. */
@Composable
internal fun BookLine(words: String, book: SpaceBook, says: String = "Open the book", open: (bookId: String) -> Unit) = Box(
    Modifier.reaching().clickable(onClickLabel = says, role = Role.Button) { open(book.id) }.heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart,
) {
    val ink = Theme.colors.ink
    Text(buildAnnotatedString {
        append("$words ")
        withStyle(SpanStyle(color = ink, fontWeight = FontWeight.SemiBold)) { append(book.title) }
    }, Modifier.seen(), color = Theme.colors.inkMuted, style = Theme.callout)
}
