package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.LeaguePlace
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Lines
import live.bookworms.app.design.Overline
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TouchRow
import live.bookworms.rules.League
import live.bookworms.rules.Words

/** "You", or what a friend goes by. */
private fun LeaguePlace.name(me: String) = if (person.id == me) "You" else Words.firstName(person.displayName)

/** A week's two rankings: points, and days read. Beside each other where both have room. */
@Composable
internal fun LeagueBoardView(places: List<LeaguePlace>, me: String, open: (username: String) -> Unit) = BoxWithConstraints {
    val points = @Composable { room: Modifier ->
        Ranking("Points", room, places, me, open, { it.row.rank }, { Words.formatCount(it.row.points) }, { it.row.detail }) { "${Words.counted(it.row.points, "point")}, ${it.row.detail}" }
    }
    val days = @Composable { room: Modifier ->
        Ranking("Days read", room, League.byDays(places) { it.row }, me, open, { it.row.daysRank }, { "${it.row.days}/7" }, null) { "read on ${it.row.days} of 7 days" }
    }
    if (maxWidth >= 474.dp * LocalDensity.current.fontScale) Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
        points(Modifier.weight(5f))
        days(Modifier.weight(4f))
    } else Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
        points(Modifier)
        days(Modifier)
    }
}

/** Who's where by one number. [says] is all of a line but its place and its name, for TalkBack and for large text, which has no room for columns. */
@Composable
private fun Ranking(title: String, room: Modifier, places: List<LeaguePlace>, me: String, open: (String) -> Unit, rank: (LeaguePlace) -> Int, value: (LeaguePlace) -> String, detail: ((LeaguePlace) -> String)?, says: (LeaguePlace) -> String) = Column(room.fillMaxWidth()) {
    Column(Modifier.semantics(mergeDescendants = true) { heading() }) { Overline(title) }
    Lines(places, { it.person.id }) { place ->
        val name = place.name(me)
        val style = Theme.callout.copy(color = Theme.colors.ink, fontWeight = if (place.person.id == me) FontWeight.SemiBold else FontWeight.Normal, fontFeatureSettings = "tnum")
        TouchRow({ open(place.person.username) }, says = "${rank(place)}, $name, ${says(place)}", gap = 10.dp, inset = 6.dp) {
            val number = @Composable { Text("${rank(place)}", Modifier.widthIn(min = 18.dp), color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontFeatureSettings = "tnum")) }
            val face = @Composable { Avatar(place.person.avatarUrl, place.person.displayName, Modifier.size(28.dp)) }
            if (Theme.largeText) Column(Modifier.weight(1f)) {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    number()
                    face()
                    Text(name, style = style)
                }
                Text(says(place).replaceFirstChar(Char::uppercase), color = Theme.colors.inkMuted, style = Theme.footnote)
            } else {
                number()
                face()
                Column(Modifier.weight(1f)) {
                    Text(name, maxLines = 1, overflow = TextOverflow.Ellipsis, style = style)
                    if (detail != null) Text(detail(place), color = Theme.colors.inkMuted, style = Theme.footnote)
                }
                Text(value(place), maxLines = 1, softWrap = false, style = style)
            }
        }
    }
}

private val MEDALS = listOf("🥇", "🥈", "🥉")

/**
 * How a week ended: the first three, and where you came when you aren't one of them. Nothing when
 * nobody read. Each leads to who it is, but for where all of it is one way to the league (Home),
 * which has nothing to [open].
 */
@Composable
internal fun Podium(places: List<LeaguePlace>, me: String, open: ((username: String) -> Unit)?) {
    val top = League.podium(places) { it.row }
    if (top.isEmpty()) return
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(if (open == null) 8.dp else 0.dp)) {
        for (place in top) {
            val name = place.name(me)
            val says = "${Words.ordinal(place.row.rank)}: $name, ${Words.counted(place.row.points, "point")}"
            val style = Theme.callout.copy(color = Theme.colors.ink, fontWeight = if (place.person.id == me) FontWeight.SemiBold else FontWeight.Normal)
            val line = @Composable { room: Modifier ->
                Row(room, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(MEDALS[place.row.rank.coerceIn(1, 3) - 1], Modifier.clearAndSetSemantics {}, style = Theme.callout)
                    Avatar(place.person.avatarUrl, place.person.displayName, Modifier.size(26.dp))
                    Text(name, Modifier.weight(1f), maxLines = if (Theme.largeText) 3 else 1, overflow = TextOverflow.Ellipsis, style = style)
                    Text(Words.formatCount(place.row.points), maxLines = 1, softWrap = false, color = Theme.colors.inkMuted, style = Theme.callout.copy(fontFeatureSettings = "tnum"))
                }
            }
            if (open == null) line(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = says }) else TouchRow({ open(place.person.username) }, says = says, inset = 4.dp) { line(Modifier.weight(1f)) }
        }
        val mine = places.find { it.person.id == me }?.row
        if (mine != null && mine.rank > 3) Text("You came ${Words.ordinal(mine.rank)} with ${Words.counted(mine.points, "point")}.", color = Theme.colors.inkMuted, style = Theme.callout)
        Text("Week of ${League.weekLabel(top.first().row.weekStart)}", color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}
