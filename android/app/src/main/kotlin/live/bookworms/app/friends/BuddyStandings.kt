package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Choice
import live.bookworms.app.design.MenuButton
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TouchRow
import live.bookworms.rules.BuddyMember
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyReads

/**
 * Everybody in a buddy read and how far they are, furthest first, and each leads to their page (BuddyStandingsView
 * on the iPhone). How far they are is only for who joined, and a friend's rating comes once you've finished too. [menu] is what a host can do with one of them.
 */
@Composable
internal fun BuddyStandings(read: BuddyRead, me: String, person: (username: String) -> Unit, menu: ((BuddyMember) -> List<Choice>)?) = Column(Modifier.fillMaxWidth()) {
    for (member in BuddyReads.standings(read)) key(member.person.id) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            TouchRow({ person(member.person.username) }, Modifier.weight(1f)) {
                Avatar(member.person.avatarUrl, member.person.displayName, Modifier.size(32.dp).clearAndSetSemantics {})
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    Standing(if (member.person.id == me) "You" else member.person.displayName, member.role.label?.takeIf { member.joined }, if (!read.joined && member.joined) "Joined" else BuddyReads.standing(member))
                    member.percent?.takeIf { member.joined }?.let { ProgressLine(it, height = 5.dp) }
                    if (member.rated && member.rating == null) Text("Their rating shows when you finish.", color = Theme.colors.inkMuted, style = Theme.footnote)
                }
            }
            if (menu != null) {
                val choices = menu(member)
                var open by remember { mutableStateOf(false) }
                // Everybody's place stays in one line with those who have a menu.
                if (choices.isEmpty()) Spacer(Modifier.width(48.dp)) else MenuButton("More for ${member.person.displayName}", open, { open = it }, choices = choices)
            }
        }
    }
}

@Composable
private fun Standing(name: String, role: String?, at: String) {
    val who = @Composable { room: Modifier, lines: Int -> Text(name, room, maxLines = lines, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold)) }
    val small = Theme.footnote.copy(fontFeatureSettings = "tnum")
    if (Theme.largeText) Column {
        who(Modifier, 3)
        Text(listOfNotNull(role, at).joinToString(" · "), color = Theme.colors.inkMuted, style = small)
    } else Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            who(Modifier.weight(1f, fill = false), 1)
            if (role != null) Text(role, color = Theme.colors.inkMuted, style = small)
        }
        Text(at, color = Theme.colors.inkMuted, style = small)
    }
}
