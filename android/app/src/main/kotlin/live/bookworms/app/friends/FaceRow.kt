package live.bookworms.app.friends

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Instant
import live.bookworms.app.R
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Hint
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.bleeds
import live.bookworms.rules.FriendStatus
import live.bookworms.rules.Friends
import live.bookworms.rules.Person
import live.bookworms.rules.Words

/**
 * Your friends as faces in one row (FriendsBar on the iPhone): whoever reads now first, with a green
 * ring, their book and how long, then who was around last. "See all" and the last of the row open
 * the whole list, where others are found.
 */
@Composable
internal fun FaceRow(moment: FriendLists.Moment, now: Instant, doors: PeopleDoors, modifier: Modifier = Modifier) = Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
    val friends = moment.friends
    Beside(Modifier.fillMaxWidth(), under = 0.dp) {
        Text("Friends", Modifier.semantics { heading() }, style = Theme.display(26))
        if (friends.isNotEmpty()) TextButton("See all ${Words.formatCount(friends.size)}", { doors.people(false) }, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
    }
    LazyRow(Modifier.bleeds(20.dp).semantics { contentDescription = "Your friends" }, contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        items(friends, { it.id }) { FriendFace(it, moment.statuses[it.id] ?: FriendStatus(), now, doors) }
        item("add") { AddFace { doors.people(true) } }
    }
    if (friends.isEmpty()) Hint("Friends see your library and progress, even outside a club.")
}

private val FaceShape = RoundedCornerShape(14.dp)
private val Photo = 56.dp

/** The words under a face are small, so with large text they get more room. */
private val across @Composable get() = if (Theme.largeText) 104.dp else 72.dp

@Composable
private fun FriendFace(person: Person, status: FriendStatus, now: Instant, doors: PeopleDoors) = HeldFriend(person, status.book?.id, friend = true, doors) { hold ->
    val reading = status.reading
    val says = spoken(person, status, now)
    Box(
        Modifier.clip(FaceShape).combinedClickable(role = Role.Button, onLongClickLabel = hold.says, onLongClick = hold.act) { doors.person(person.username) }.semantics { contentDescription = says },
    ) {
        Column(Modifier.width(across).padding(vertical = 4.dp).clearAndSetSemantics {}, horizontalAlignment = Alignment.CenterHorizontally) {
            Box {
                Face(person, reading != null, Photo)
                if (reading != null) BookCover(reading.book.title, reading.book.author, reading.book.coverUrl, Modifier.align(Alignment.BottomEnd).offset(7.dp, 5.dp).width(22.dp), small = true)
            }
            Name(Words.firstName(person.displayName), Theme.colors.ink, Modifier.padding(top = 6.dp))
            Text(
                Friends.caption(status, now).orEmpty(), color = if (reading != null) Theme.colors.success else Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = Theme.footnote.copy(fontWeight = if (reading != null) FontWeight.SemiBold else FontWeight.Normal, fontFeatureSettings = "tnum"),
            )
        }
    }
}

/** "Ana Reyes, reading Emma for 18 min". */
private fun spoken(person: Person, status: FriendStatus, now: Instant): String {
    val reading = status.reading ?: return listOfNotNull(person.displayName, Friends.line(status, now)).joinToString()
    val time = Friends.readingTime(reading.startedAt, now)
    return "${person.displayName}, reading ${reading.book.title}${if (time[0].isDigit()) " for " else ", "}$time"
}

@Composable
private fun Name(words: String, color: Color, modifier: Modifier = Modifier) = Text(words, modifier, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))

@Composable
private fun AddFace(open: () -> Unit) = Box(Modifier.clip(FaceShape).clickable(role = Role.Button, onClick = open).semantics { contentDescription = "Add a friend" }) {
    val line = Theme.colors.fieldEdge
    Column(Modifier.width(across).padding(vertical = 4.dp).clearAndSetSemantics {}, horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(Photo), contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize().padding(1.dp)) { drawCircle(line, style = Stroke(1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx())))) }
            TextIcon(R.drawable.plus, 22.dp, Theme.colors.inkMuted)
        }
        Name("Add", Theme.colors.inkMuted, Modifier.padding(top = 6.dp))
    }
}
