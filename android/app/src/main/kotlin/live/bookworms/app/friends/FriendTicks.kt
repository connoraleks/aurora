package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TickMark
import live.bookworms.rules.Person

/** Friends to tick, by their ids. Two of one name are told apart, and with the [most] ticked the others can't be. */
@Composable
internal fun FriendTicks(all: List<Person>, ticked: List<String>, enabled: Boolean, most: Int? = null, tick: (String) -> Unit) = Column(Modifier.fillMaxWidth()) {
    val twice = all.groupingBy { it.displayName }.eachCount()
    val full = most != null && all.count { it.id in ticked } >= most
    for (friend in all) {
        val on = friend.id in ticked
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).toggleable(on, enabled && (on || !full), Role.Checkbox) { tick(friend.id) }.heightIn(min = 52.dp).alpha(if (full && !on) 0.4f else 1f),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            TickMark(on)
            Avatar(friend.avatarUrl, friend.displayName, Modifier.size(32.dp).clearAndSetSemantics {})
            Text(if (twice.getValue(friend.displayName) > 1) "${friend.displayName} (@${friend.username})" else friend.displayName, Modifier.weight(1f), style = Theme.callout)
        }
    }
}
