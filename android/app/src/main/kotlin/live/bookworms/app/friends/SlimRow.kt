package live.bookworms.app.friends

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.home.PanelShape

/** One slim row among your friends that leads to a page of its own (SocialRowLink on the iPhone). Its line stands out when somebody there waits for your [answer]. */
@Composable
internal fun SlimRow(@DrawableRes icon: Int, title: String, detail: String, answer: Boolean, open: () -> Unit, modifier: Modifier = Modifier) = GlassPanel(modifier.fillMaxWidth().clip(PanelShape).clickable(role = Role.Button, onClick = open), padding = 14.dp) {
    Row(Modifier.heightIn(min = 48.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(36.dp).background(Theme.colors.accentSoft, CircleShape), contentAlignment = Alignment.Center) { TextIcon(icon, 20.dp, Theme.colors.accent) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Text(detail, color = if (answer) Theme.colors.accent else Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = if (answer) FontWeight.SemiBold else FontWeight.Normal))
        }
        Chevron()
    }
}
