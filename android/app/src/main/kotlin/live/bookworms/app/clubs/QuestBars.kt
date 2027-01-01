package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Theme
import live.bookworms.rules.Quest

/** How far a club is with each quest it's on. Nothing when it's on none. */
@Composable
internal fun QuestBars(quests: List<Quest>, heading: Boolean = true) {
    val open = quests.filter { !it.earned }
    if (open.isEmpty()) return
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (heading) Text("Club quests", Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        for (quest in open) Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(quest.title, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
            ProgressLine(quest.share * 100.0, height = 6.dp)
            val far = @Composable { Text(quest.progressText, color = Theme.colors.inkMuted, style = Theme.footnote) }
            val yours = @Composable { quest.yours?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) } }
            if (Theme.largeText) {
                far()
                yours()
            } else Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                far()
                yours()
            }
        }
    }
}
