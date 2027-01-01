package live.bookworms.app.clubs

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.first
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubMember
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.HeldTitle
import live.bookworms.rules.Superlative
import live.bookworms.rules.Superlatives

/**
 * The titles a club hands out and who holds them (ClubSuperlativesView on the iPhone). While they're off only who
 * runs the club hears of them, with the way to their switch.
 */
@Composable
internal fun SuperlativesPart(club: Club, titles: Superlatives, me: String, doors: ClubDoors) {
    if (!titles.on) {
        if (club.role.isAdmin) GlassPanel {
            Column {
                Hint("Superlatives are off. They hand out a few friendly titles, like ${Superlative.Talker.title} and ${Superlative.PageTurner.title}.")
                TextButton("Turn on superlatives", { doors.switches(club.id) }, color = Theme.colors.accent)
            }
        }
        return
    }
    // One who isn't there anymore takes the title along, also when two share it.
    val held = titles.titles.mapNotNull { title -> title.holders.mapNotNull { id -> club.members.find { it.userId == id && it.person != null } }.takeIf { it.size == title.holders.size }?.let { title to it } }
    Part("Superlatives", "Last ${Superlatives.DAYS} days") {
        titles.copy(titles = held.map { it.first }).note?.let { Hint(it) }
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { for ((title, holders) in held) Held(title, holders, me, doors.person) }
    }
}

private val FaceSize = 36.dp
private val FaceOver = (-10).dp

@Composable
private fun Held(title: HeldTitle, holders: List<ClubMember>, me: String, open: (username: String) -> Unit) {
    val faces = @Composable { room: Modifier -> Box(room.clearAndSetSemantics {}) { Faces(holders, FaceOver, FaceSize) } }
    val words = @Composable { room: Modifier ->
        Column(room) {
            Text(title.which.title, style = Theme.display(17))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                holders.forEachIndexed { at, one -> Holder(if (one.userId == me) "You" else one.name, second = at > 0) { one.person?.let { open(it.username) } } }
            }
            Text(title.reason, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
    if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        faces(Modifier)
        words(Modifier)
    } else Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        // Room for two on every line, so the words stand under each other.
        faces(Modifier.width(FaceSize * 2 + FaceOver))
        words(Modifier.weight(1f))
    }
}

/** A name that leads to its person. A finger has room over the title and under it, which lead nowhere. */
@Composable
private fun Holder(name: String, second: Boolean, open: () -> Unit) = Box(
    Modifier.reaching().clickable(role = Role.Button, onClick = open).semantics { contentDescription = name }.defaultMinSize(48.dp, 48.dp), contentAlignment = Alignment.CenterStart,
) { Text(if (second) "and $name" else name, Modifier.seen().clearAndSetSemantics {}, style = Theme.callout) }
