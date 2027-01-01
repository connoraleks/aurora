package live.bookworms.app.home

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import java.time.Instant
import live.bookworms.app.R
import live.bookworms.app.data.ReadingNow
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Overline
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.Face
import live.bookworms.app.friends.HeldFriend
import live.bookworms.app.friends.LeagueStore
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.asReading
import live.bookworms.rules.Cheers
import live.bookworms.rules.FriendStatus
import live.bookworms.rules.Friends
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.Words

/** What Home shows of others, and where it leads: to people, and by [cheers] to all the cheers you got. */
class HomeFriends(val activity: ActivityStore, val doors: PeopleDoors, val cheers: () -> Unit, val league: LeagueStore, val board: () -> Unit, val now: () -> Instant = Instant::now)

/** Who has a book open right now (ReadingNowStrip on the iPhone), in a row that runs off the page's [sides]. Who's only in a club with you isn't among your [friends]. */
@Composable
internal fun ReadingNowRow(reading: List<ReadingNow>, friends: Set<String>, now: Instant, doors: PeopleDoors, sides: PaddingValues, modifier: Modifier = Modifier) = Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
    Row(Modifier.padding(sides), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(7.dp).background(Theme.colors.success, CircleShape))
        Overline("Reading now")
    }
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(sides), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        for (one in reading) key(one.userId) { Reader(one, one.userId in friends, now, doors) }
    }
}

@Composable
private fun Reader(one: ReadingNow, friend: Boolean, now: Instant, doors: PeopleDoors) = HeldFriend(one.person, one.book.id, friend, doors) { hold ->
    val across = if (Theme.largeText) 200.dp else 140.dp
    GlassPanel(
        Modifier.clip(PanelShape).combinedClickable(role = Role.Button, onClickLabel = "Open their page", onLongClickLabel = hold.says, onLongClick = hold.act) { doors.person(one.person.username) }, padding = 0.dp,
    ) {
        Row(Modifier.padding(horizontal = 12.dp, vertical = 9.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.clearAndSetSemantics {}) { Face(one.person, reading = true, 34.dp) }
            Column(Modifier.width(across), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                val line = @Composable { words: String, color: Color, style: TextStyle -> Text(words, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis, style = style) }
                line(Words.firstName(one.person.displayName), Theme.colors.ink, Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                line(one.book.title, Theme.colors.inkMuted, Theme.footnote)
                line(Friends.caption(FriendStatus(one.asReading()), now).orEmpty(), Theme.colors.inkMuted, Theme.footnote.copy(fontFeatureSettings = "tnum"))
            }
        }
    }
}

/** Who cheered you on lately, those for one thing on one line. A tap leads to all of them, and the cross puts them away. */
@Composable
internal fun CheersForYou(cheers: List<ReceivedCheer>, open: () -> Unit, clear: () -> Unit, modifier: Modifier = Modifier) =
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Column(
            Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClickLabel = "See all your cheers", onClick = open).heightIn(min = 48.dp).padding(vertical = 4.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
        ) {
            for (line in Cheers.lines(cheers.take(CHEERS))) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                // It hangs to the left, so a second line starts under the name.
                Text(line.cheer.emoji, Modifier.semantics { contentDescription = line.cheer.label }, style = Theme.callout)
                Text(
                    buildAnnotatedString {
                        withStyle(SpanStyle(color = Theme.colors.ink, fontWeight = FontWeight.SemiBold)) { append(line.names) }
                        append(" cheered ${line.subject}")
                    },
                    color = Theme.colors.inkMuted, maxLines = if (Theme.largeText) 5 else 2, overflow = TextOverflow.Ellipsis, style = Theme.callout,
                )
            }
        }
        // Its mark lines up with the page's edge.
        IconButton(clear, Modifier.offset(x = 14.dp).size(48.dp).semantics { contentDescription = "Clear cheers" }) { TextIcon(R.drawable.close, 20.dp, Theme.colors.inkMuted) }
    }

/** How many cheers Home tells of. */
private const val CHEERS = 3
