package live.bookworms.app.notifications

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.offset
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.Badge
import live.bookworms.app.design.RoundButton
import live.bookworms.app.settings.SettingsGear
import live.bookworms.rules.Words

/** How much is [unread], and the way to the list of it. */
class Bell(val unread: Int, val open: () -> Unit)

/** What the bell says, on any tab's first page. */
val LocalBell = compositionLocalOf<Bell?> { null }

/** The bell with how much is unread, and the gear: what stands at the top right of every tab. */
@Composable
fun HeadButtons() = Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    LocalBell.current?.let { bell ->
        Box {
            RoundButton(R.drawable.bell, if (bell.unread > 0) "Notifications, ${bell.unread} unread" else "Notifications", bell.open)
            CountDot(bell.unread, Modifier.align(Alignment.TopEnd).offset(x = 4.dp, y = (-4).dp))
        }
    }
    SettingsGear()
}

/** A count on a corner of a button or an icon, which says it itself. */
@Composable
internal fun CountDot(count: Int, modifier: Modifier = Modifier) {
    if (count > 0) Box(modifier.clearAndSetSemantics {}) { Badge(Words.upTo99(count)) }
}
