package live.bookworms.app.book

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import live.bookworms.app.R
import live.bookworms.app.clubs.ClubDoors
import live.bookworms.app.clubs.PassedYou
import live.bookworms.app.clubs.RaceLine
import live.bookworms.app.clubs.RacingFace
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookMeeting
import live.bookworms.app.data.ClubRead
import live.bookworms.app.data.Me
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.Race
import live.bookworms.rules.Words

/** A club of yours that has the book. The [places] are where everyone is in it while it's being read, and none when they couldn't be asked. The [meeting] is the next one about it. */
data class ClubOnBook(val read: ClubRead, val places: List<ClubPlace> = emptyList(), val meeting: BookMeeting? = null)

private val ORDER = listOf("current", "upcoming", "finished")

/** Those on it now come first. */
internal suspend fun Backend.clubsOn(bookId: String): List<ClubOnBook> = coroutineScope {
    val reads = clubsReading(bookId).sortedBy { read -> ORDER.indexOf(read.status).takeIf { it >= 0 } ?: ORDER.size }
    val meetings = async { if (reads.isEmpty()) emptyList() else orNone { meetingsAbout(reads.map { it.clubBookId }) } }
    val places = reads.map { read -> async { if (read.status != "current") emptyList() else orNone { clubPlaces(read.clubBookId) } } }.awaitAll()
    reads.mapIndexed { i, read -> ClubOnBook(read, places[i], meetings.await().find { it.clubBookId == read.clubBookId }) }
}

/** What isn't known of a club is left out of it. */
private suspend fun <T> orNone(ask: suspend () -> List<T>): List<T> = try {
    ask()
} catch (_: BackendError) {
    emptyList()
}

/** Where a club on a book's page leads, and [you] for your own face on its line. */
internal class ClubWays(val doors: ClubDoors, val you: Me?)

/** A club, everyone's place in the book, and what's said about it (BookPeopleCard.clubBlock on the iPhone). */
@Composable
internal fun ClubOnIt(club: PeopleRows.Club, me: String, ways: ClubWays) = Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.background(Theme.colors.accentSoft, RoundedCornerShape(12.dp)).padding(8.dp)) { TextIcon(R.drawable.groups, 20.dp, Theme.colors.accent) }
        Box(Modifier.weight(1f).reaching().clip(RoundedCornerShape(8.dp)).clickable(onClickLabel = "Open club", role = Role.Button) { ways.doors.club(club.id) }.heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
            Column(Modifier.seen(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(buildAnnotatedString {
                    withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(club.name) }
                    append(" ${club.line}")
                }, style = Theme.callout)
                club.meets?.let { Text(it.line, color = Theme.colors.inkMuted, style = Theme.footnote) }
            }
        }
    }
    if (club.race.isNotEmpty()) {
        RaceLine(club.race, me, Race.spoken(club.race, me) { if (it == me) "You" else club.people[it]?.displayName ?: "A clubmate" }, { id ->
            if (id == me) RacingFace(ways.you?.avatarUrl, ways.you?.displayName ?: "You", yours = true) else RacingFace(club.people[id]?.avatarUrl, club.people[id]?.displayName ?: "?", yours = false)
        })
        PassedYou(club.race, me) { club.people[it]?.displayName }
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        SmallPill(if (club.fresh > 0) "Discussion · ${Words.fresh(club.fresh)}" else "Discussion", { ways.doors.talk(club.id, club.clubBookId) }, icon = R.drawable.comment, strong = club.fresh > 0)
        club.meets?.let { SmallPill("Meeting", { ways.doors.meeting(club.id, it.id) }, icon = R.drawable.calendar) }
    }
}
