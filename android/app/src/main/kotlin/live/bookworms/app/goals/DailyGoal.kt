package live.bookworms.app.goals

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.DailyGoal
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Beside
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.NumberStepper
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.stats.GoalRing
import live.bookworms.app.stats.Small
import live.bookworms.rules.DayActivity
import live.bookworms.rules.Days
import live.bookworms.rules.PaceUnit
import live.bookworms.rules.Rings
import live.bookworms.rules.Words

/** Today's goal and the reading days of the past week (DailyGoalPanel on the iPhone). The numbers are the daily rings', so they always agree with them. */
@Composable
internal fun DailyGoalCard(stats: ReadingStats, goals: Goals) {
    var editing by rememberSaveable { mutableStateOf(false) }
    TitledCard("Every day", end = { Change(null, "Change your daily goal") { editing = true } }) {
        stats.rings.find { it.key == "today" }?.let { Today(it) }
        stats.rings.find { it.key == "week" }?.let { week ->
            RowDivider()
            Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                Text("${week.caption} this week", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                if (week.closed) Text("Done", color = Theme.colors.success, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
            }
            ReadingDaysOf(stats.lastSevenDays)
        }
    }
    if (editing) DailyGoalSheet(stats.daily, goals) { editing = false }
}

@Composable
private fun Today(today: ReadingStats.Ring) {
    // An older version of the app kept no numbers.
    val counted = today.target > 0
    val ring = @Composable { GoalRing(today.fraction.toFloat(), if (counted) Words.formatCount(today.value) else "${(today.fraction * 100).toInt()}%") }
    val words = @Composable { modifier: Modifier ->
        Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("${today.caption} today", style = Theme.display(17))
            if (counted) Text(Rings.toGo(today.value, today.target, today.closed, today.unit), color = if (today.closed) Theme.colors.success else Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
    val one = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}
    if (Theme.largeText) {
        Column(one, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            ring()
            words(Modifier)
        }
    } else {
        Row(one, horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            ring()
            words(Modifier.weight(1f))
        }
    }
}

/** A mark for each day, filled when you read on it. */
@Composable
private fun ReadingDaysOf(days: List<DayActivity>) = Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "Read on ${days.count { it.wasRead }} of the last ${days.size} days" }) {
    for (day in days) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.size(20.dp).then(if (day.wasRead) Modifier.background(Theme.colors.success, CircleShape) else Modifier.border(2.dp, Theme.colors.fieldEdge, CircleShape)))
            Small(Days.text(day.date, "EEEEE"), Theme.colors.inkMuted)
        }
    }
}

/** What closes the day's ring and the week's (RingGoalsSheet on the iPhone). */
@Composable
private fun DailyGoalSheet(now: DailyGoal, goals: Goals, close: () -> Unit) {
    val first = rememberSaveable(saver = keptAsText()) { now }
    var unit by rememberSaveable { mutableStateOf(PaceUnit.entries.find { it.key == first.unit } ?: PaceUnit.Pages) }
    var pages by rememberSaveable { mutableStateOf(first.pages) }
    var minutes by rememberSaveable { mutableStateOf(first.minutes) }
    var days by rememberSaveable { mutableStateOf(first.weekDays) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("daily goal")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    val byPages = unit == PaceUnit.Pages
    val number = if (byPages) pages else minutes
    // Only what's different, and of a day only what it counts now.
    val changed = DailyGoal(
        pages = pages.takeIf { byPages && it != first.pages }, unit = unit.key.takeIf { it != first.unit },
        minutes = minutes.takeIf { !byPages && it != first.minutes }, weekDays = days.takeIf { it != first.weekDays },
    )
    AppSheet(
        "Daily goal",
        close = {
            saving.left(goals.notes::show)
            close()
        },
        done = saving.done(unsaved = changed != DailyGoal()),
        action = SheetAction("Save", saving.busy, enabled = number != null && number in 1..unit.most && days != null && days in 1..7) {
            wrong = null
            saving.run { goals.setDaily(changed) }
        },
    ) {
        Segments("Today ring counts", PaceUnit.entries, unit, { it.name }) { unit = it }
        FormPart(
            if (byPages) "Listening counts as the pages you heard: half of a 400-page audiobook is 200 pages."
            else "Counts the time you log with the reading timer or by hand, and audiobook listening.",
        ) {
            key(unit) { NumberStepper("${unit.name} a day", number, 1..unit.most, 5) { if (byPages) pages = it else minutes = it } }
        }
        FormPart("The week ring closes when you read on that many days.", wrong) { NumberStepper("Reading days a week", days, 1..7) { days = it } }
    }
}
