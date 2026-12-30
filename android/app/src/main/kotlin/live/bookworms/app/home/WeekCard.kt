package live.bookworms.app.home

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.Beside
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.stats.GoalSummary
import live.bookworms.app.stats.WEEK_LEAST
import live.bookworms.app.stats.WeekBars
import live.bookworms.rules.ReadingDays

/**
 * Your week and the year's goal (ThisWeekCard on the iPhone). The whole card is one button to all
 * your stats. A [compact] one stands beside another card: its words share their lines, and what
 * height that one has over goes to the bars.
 */
@Composable
internal fun WeekCard(stats: ReadingStats, compact: Boolean, open: () -> Unit, modifier: Modifier = Modifier) = GlassPanel(modifier.fillMaxWidth().clip(PanelShape).clickable(role = Role.Button, onClick = open)) {
    val title = @Composable { Text("This week", style = Theme.display(22)) }
    val quiet = @Composable { words: String -> Text(words, color = Theme.colors.inkMuted, style = Theme.footnote) }
    // What was read without a page count or a length isn't in the week's sum. The bars show it.
    val uncounted = stats.thisWeek.pages == 0 && stats.thisWeek.seconds == 0 && stats.lastSevenDays.any { it.wasRead }
    val amount = @Composable { if (!uncounted) quiet(ReadingDays.amount(stats.thisWeek.pages, stats.thisWeek.seconds)) }
    val streak = @Composable { quiet(ReadingDays.streak(stats.streaks.current, stats.streaks.atRisk, stats.lastSevenDays)) }
    val space = if (compact) 12.dp else 16.dp
    Column(if (compact) Modifier.fillMaxHeight() else Modifier, verticalArrangement = Arrangement.spacedBy(space)) {
        if (compact) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                    title()
                    More("See all stats")
                }
                Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                    streak()
                    amount()
                }
            }
            WeekBars(stats.lastSevenDays, stats.today, Modifier.weight(1f).heightIn(min = WEEK_LEAST))
        } else {
            Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                title()
                amount()
            }
            More("See all stats")
            streak()
            WeekBars(stats.lastSevenDays, stats.today)
        }
        stats.currentGoal?.let {
            RowDivider()
            GoalSummary(it, stats.year.year, ring = if (compact) 46.dp else 56.dp)
        }
    }
}

/** Says where a card that's a button leads. */
@Composable
private fun More(words: String) = Row(verticalAlignment = Alignment.CenterVertically) {
    Text(words, color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    TextIcon(R.drawable.forward, 18.dp, Theme.colors.accent)
}
