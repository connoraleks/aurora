package live.bookworms.app.home

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.stats.GoalSummary
import live.bookworms.app.stats.WEEK_LEAST
import live.bookworms.app.stats.WeekBars
import live.bookworms.rules.ReadingDays
import live.bookworms.rules.Trophy

/**
 * Your week and the year's goal (ThisWeekCard on the iPhone). The week is one button to all your
 * [stats], what's under it another to your [goals], and at its foot is the achievement you're
 * closest to, [almost], which leads to all of them. A [compact] one stands beside another card:
 * its words share their lines, and what height that one has over goes to the bars. While Home has [asked] for a goal this card doesn't.
 */
@Composable
internal fun WeekCard(week: ReadingStats, compact: Boolean, almost: Trophy?, stats: () -> Unit, goals: () -> Unit, trophy: (key: String) -> Unit, modifier: Modifier = Modifier, asked: Boolean = false) = GlassPanel(modifier.fillMaxWidth(), padding = 0.dp) {
    val space = if (compact) 12.dp else 16.dp
    val goal = week.currentGoal
    val goalRow = goal != null || !asked
    Column(if (compact) Modifier.fillMaxHeight() else Modifier) {
        Week(week, compact, space, (if (compact) Modifier.weight(1f) else Modifier).clickable(role = Role.Button, onClick = stats).padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = if (goalRow || almost != null) space else 20.dp))
        if (goalRow) RowDivider(Modifier.padding(horizontal = 20.dp))
        val inner = Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = goals).heightIn(min = 48.dp).padding(start = 20.dp, end = 20.dp, top = space, bottom = if (almost == null) 20.dp else space)
        if (!goalRow) Unit else if (compact && goal != null) {
            Row(inner, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                GoalSummary(goal, week.year.year, Modifier.weight(1f), ring = 46.dp)
                Chevron()
            }
        } else {
            Column(inner, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                goal?.let { GoalSummary(it, week.year.year) }
                More(if (goal == null && week.upcomingGoal?.goal == null) "Set a goal" else "See your goals")
            }
        }
        if (almost != null) {
            RowDivider(Modifier.padding(horizontal = 20.dp))
            AlmostThereRow(almost, Modifier.clickable(role = Role.Button) { trophy(almost.key) }.padding(start = 20.dp, end = 20.dp, top = space, bottom = 20.dp))
        }
    }
}

@Composable
private fun Week(stats: ReadingStats, compact: Boolean, space: Dp, modifier: Modifier) = Column(modifier, verticalArrangement = Arrangement.spacedBy(space)) {
    val title = @Composable { Text("This week", style = Theme.display(22)) }
    val quiet = @Composable { words: String -> Text(words, color = Theme.colors.inkMuted, style = Theme.footnote) }
    // What was read without a page count or a length isn't in the week's sum. The bars show it.
    val uncounted = stats.thisWeek.pages == 0 && stats.thisWeek.seconds == 0 && stats.lastSevenDays.any { it.wasRead }
    val amount = @Composable { if (!uncounted) quiet(ReadingDays.amount(stats.thisWeek.pages, stats.thisWeek.seconds)) }
    val streak = @Composable { quiet(ReadingDays.streak(stats.streaks.current, stats.streaks.atRisk, stats.lastSevenDays)) }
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
}

/** Says where a card that's a button leads. */
@Composable
private fun More(words: String) = Row(verticalAlignment = Alignment.CenterVertically) {
    Text(words, color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    TextIcon(R.drawable.forward, 18.dp, Theme.colors.accent)
}
