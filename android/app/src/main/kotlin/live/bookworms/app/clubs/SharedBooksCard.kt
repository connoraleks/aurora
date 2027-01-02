package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubMember
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.EvenGrid
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.friends.Lit
import live.bookworms.app.friends.PageCover
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.SharedBooks
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Words

private const val ACROSS = 4
private const val FACES = 4
private val FaceSize = 22.dp

/** The books two or more members finished, most readers first, with who read each (SharedBooksCard on the iPhone). One row of them, and the rest on a tap. Whose reading counts is the database's to say. */
@Composable
internal fun SharedBooksCard(club: Club, room: ClubRoom, me: String, doors: ClubDoors) {
    var all by rememberSaveable { mutableStateOf(false) }
    val more = if (room.shared.size <= SharedBooks.SHOWN) null else (@Composable { CardAction(if (all) "Show fewer" else "All ${Words.formatCount(room.sharedCount)}") { all = !all } })
    TitledCard("Books in common", end = more) {
        if (room.shared.isEmpty()) return@TitledCard Hint(SharedBooks.empty(club.members.size))
        val who = club.members.associateBy { it.userId }
        EvenGrid(if (all) room.shared else room.shared.take(SharedBooks.SHOWN), { ACROSS }, { it.book.id }, under = 16.dp) { shared ->
            val readers = shared.readers.mapNotNull(who::get)
            PageCover(shared.book, doors.book, says = "${shared.book.title}, read by ${SharedBooks.readers(readers.map { if (it.userId == me) "you" else it.name })}") {
                Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
                    Lit(shared.book, Modifier.fillMaxWidth())
                    Faces(readers.take(FACES))
                }
            }
        }
        if (all && room.sharedCount > room.shared.size) Hint("The ${Words.formatCount(room.shared.size)} with the most readers.")
        SharedBooks.line(room.shared, club.members.size)?.let { BookLine(it.text, it.book, doors.book) }
    }
}

/** They overlap a little, and more under a cover too narrow for that. */
@Composable
private fun Faces(readers: List<ClubMember>) = BoxWithConstraints(Modifier.fillMaxWidth()) {
    Faces(readers, if (readers.size < 2) 0.dp else min((-4).dp, (maxWidth - FaceSize * readers.size) / (readers.size - 1)))
}

/** The same in a line with something else, that [gap] apart. */
@Composable
internal fun Faces(people: List<ClubMember>, gap: Dp, size: Dp = FaceSize) = Row(horizontalArrangement = Arrangement.spacedBy(gap)) {
    // An initial's tint is see-through: without this the next face shows in it.
    for (one in people) Avatar(one.person?.avatarUrl, one.name, Modifier.size(size).background(Theme.card.surfaceRaised, CircleShape))
}

/** A line about a [book] that leads to it, its title standing out. */
@Composable
internal fun BookLine(words: String, book: SpaceBook, open: (bookId: String) -> Unit) = Box(
    Modifier.reaching().clickable(onClickLabel = "Open the book", role = Role.Button) { open(book.id) }.heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart,
) {
    val ink = Theme.colors.ink
    Text(buildAnnotatedString {
        append("$words ")
        withStyle(SpanStyle(color = ink, fontWeight = FontWeight.SemiBold)) { append(book.title) }
    }, Modifier.seen(), color = Theme.colors.inkMuted, style = Theme.callout)
}
