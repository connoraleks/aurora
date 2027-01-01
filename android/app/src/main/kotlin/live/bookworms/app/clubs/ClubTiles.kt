package live.bookworms.app.clubs

import androidx.annotation.DrawableRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Badge
import live.bookworms.app.design.EvenGrid
import live.bookworms.app.design.Fresh
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme

/** A page of the club, with where it stands. Without a [status] nobody knows that yet. [fresh] is how much is new there, and [yours] when it waits for you. */
internal class ClubTile(val title: String, @DrawableRes val icon: Int, val status: String?, val fresh: Int = 0, val yours: Boolean = false, val open: () -> Unit)

/** Three across, or two where that leaves no gap or the type is large. */
@Composable
internal fun ClubTiles(tiles: List<ClubTile>) {
    val across = if (Theme.largeText || tiles.size % 3 != 0) 2 else 3
    EvenGrid(tiles, { across }, { it.title }, gap = 10.dp, under = 10.dp, equal = true) { Face(it) }
}

@Composable
private fun Face(tile: ClubTile) = GlassPanel(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).clickable(role = Role.Button, onClick = tile.open), corner = 18.dp, padding = 0.dp) {
    Column(Modifier.fillMaxWidth().heightIn(min = 96.dp).padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.SpaceBetween) {
        Row(Modifier.fillMaxWidth().padding(bottom = 6.dp), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            TextIcon(tile.icon, 24.dp, Theme.colors.accent)
            if (tile.fresh > 0) Fresh(tile.fresh) else if (tile.yours) Badge("1", says = "Your turn")
        }
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            val lines = if (Theme.largeText) 4 else 1
            Text(tile.title, color = Theme.colors.ink, maxLines = lines, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            tile.status?.let { Text(it, color = Theme.colors.inkMuted, maxLines = lines, overflow = TextOverflow.Ellipsis, style = Theme.footnote) }
        }
    }
}
