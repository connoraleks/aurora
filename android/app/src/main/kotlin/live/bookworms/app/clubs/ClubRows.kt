package live.bookworms.app.clubs

import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Badge
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme

/** A page of the club, with where it stands and what waits for you there. Without a [status] nobody knows that yet. */
internal class ClubRow(val title: String, @DrawableRes val icon: Int, val status: String?, val badge: RowBadge? = null, val open: () -> Unit)

/** "Your turn". Not [spoken] where the row's status says it already. */
internal class RowBadge(val words: String, val spoken: Boolean = true)

/** Ways into the club, each across the whole card. */
@Composable
internal fun ClubRows(rows: List<ClubRow>) = GlassPanel(Modifier.fillMaxWidth(), padding = 0.dp) {
    Box(Modifier.padding(horizontal = 18.dp, vertical = 5.dp)) {
        Lines(rows, { it.title }) { row ->
            val large = Theme.largeText
            val mark = @Composable { row.badge?.let { badge -> Box(if (badge.spoken) Modifier else Modifier.clearAndSetSemantics {}) { Badge(badge.words) } } ?: Unit }
            OpenRow(row.title, listOfNotNull(row.status), row.open, under = { if (large) mark() }, end = { if (!large) mark() }) { TextIcon(row.icon, 24.dp, Theme.colors.accent) }
        }
    }
}
