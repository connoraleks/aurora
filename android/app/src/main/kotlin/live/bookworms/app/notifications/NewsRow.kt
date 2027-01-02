package live.bookworms.app.notifications

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.design.Swiped
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TouchRow
import live.bookworms.rules.AppPlace
import live.bookworms.rules.Notification

/** What can be done with something new. [read] marks it read, and [open] goes where it leads. [covers]: swear words in it are covered. */
internal class NewsMoves(val covers: Boolean, val open: (AppPlace) -> Unit, val read: (Notification) -> Unit)

/**
 * Something new: a dot while it is, what happened, a line of it and how long ago. A tap opens what
 * it's about. Its cross marks it read without that, and so does a swipe to either side.
 */
@Composable
internal fun NewsRow(row: Notification, now: Instant, moves: NewsMoves) {
    val text = remember(row, moves.covers) { row.text(ZoneId.systemDefault(), moves.covers) }
    val place = remember(row) { row.place }
    val fresh = row.isUnread
    val large = Theme.largeText
    val age = @Composable { Text(row.age(now), color = Theme.colors.inkMuted, maxLines = 1, style = Theme.footnote.copy(fontFeatureSettings = "tnum")) }
    Swiped(fresh, { moves.read(row) }) {
        Row(verticalAlignment = Alignment.Top) {
            val tap = {
                moves.read(row)
                place?.let(moves.open)
                Unit
            }
            TouchRow(tap.takeIf { fresh || place != null }, Modifier.weight(1f), says = "${if (fresh) "New: " else ""}${text.title}${text.body?.let { ". $it" }.orEmpty()}, ${row.ago(now)}") {
                // In the middle of the first line, however large that is.
                val line = with(LocalDensity.current) { Theme.callout.run { fontSize.toDp() * (lineHeight.value / fontSize.value) } }
                Box(Modifier.align(Alignment.Top).padding(top = (line - 8.dp) / 2).size(8.dp).background(if (fresh) Theme.colors.accent else Color.Transparent, CircleShape))
                Column(Modifier.align(Alignment.Top).weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(text.title, color = if (fresh) Theme.colors.ink else Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = if (fresh) FontWeight.SemiBold else FontWeight.Normal))
                    text.body?.let { Text(it, color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.callout) }
                    if (large) age()
                }
                if (!large) Box(Modifier.align(Alignment.Top).padding(top = 2.dp)) { age() }
            }
            if (fresh) IconButton({ moves.read(row) }, Modifier.offset(x = 14.dp).size(48.dp).semantics { contentDescription = "Mark read: ${text.title}" }) {
                // On the height of the first line.
                TextIcon(R.drawable.close, 20.dp, Theme.colors.inkMuted, Modifier.offset(y = if (large) 2.dp else (-6).dp))
            }
        }
    }
}
