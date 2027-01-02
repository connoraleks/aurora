package live.bookworms.app.home

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.rules.YearGoals

/** "Set your 2027 reading goal", in December and January (GoalPromptCard on the iPhone). It goes once the [year] has one, or when you [close] it. */
@Composable
internal fun GoalPrompt(year: Int, later: Boolean, set: () -> Unit, close: () -> Unit, modifier: Modifier = Modifier) = GlassPanel(modifier.fillMaxWidth()) {
    Column {
        Closable("Set your $year reading goal", "Hide reading goal card", close)
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(YearGoals.promptText(later), color = Theme.colors.inkMuted, style = Theme.callout)
            SmallPill("Set a goal", set, strong = true)
        }
    }
}
