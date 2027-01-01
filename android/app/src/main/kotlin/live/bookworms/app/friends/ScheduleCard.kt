package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Lines
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.library.label
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddySchedule
import live.bookworms.rules.BuddyWeek
import live.bookworms.rules.Days
import live.bookworms.rules.WeekStanding

/** "Week 2 · Dec 28 – Jan 3" */
internal fun BuddyWeek.days(at: Int) = "Week ${at + 1} · ${Days.shortDay(starts)} – ${Days.shortDay(ends)}"

/** What there is to read each week, and how you stand, as of [today]. A host may [change] it. */
@Composable
internal fun ScheduleCard(read: BuddyRead, mine: Double?, today: String, change: (() -> Unit)?) = TitledCard("Schedule") {
    val none = read.starts == null && read.ends == null
    if (read.weeks.isEmpty()) Text(
        when {
            change != null -> "Pick dates and split the book into weeks. Everyone gets a reminder the morning each week starts."
            none -> "No dates yet. The hosts can add them."
            else -> "No weekly schedule yet. The hosts can add one."
        },
        color = Theme.colors.inkMuted, style = Theme.callout,
    ) else {
        val on = BuddySchedule.now(read.weeks, today)
        Lines(read.weeks.withIndex().toList(), { it.index }) { (at, week) ->
            Beside(Modifier.fillMaxWidth().padding(vertical = 8.dp).semantics(mergeDescendants = true) {}, under = 2.dp) {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(week.days(at), color = Theme.colors.inkMuted, style = Theme.footnote)
                    Text(week.label, style = if (at == on) Theme.callout.copy(fontWeight = FontWeight.SemiBold) else Theme.callout)
                }
                when (BuddySchedule.standing(week, mine, today)) {
                    WeekStanding.Done -> Text("Done", color = Theme.colors.inkMuted, style = Theme.footnote)
                    WeekStanding.Now -> Strong("This week")
                    WeekStanding.Behind -> Strong("Catch up")
                    WeekStanding.Later -> {}
                }
            }
        }
    }
    if (change != null) SmallPill(if (none && read.weeks.isEmpty()) "Add a schedule" else "Change the schedule", change, icon = R.drawable.calendar)
}

@Composable
private fun Strong(words: String) = Text(words, color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
