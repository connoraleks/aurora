package live.bookworms.app.goals

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Beside
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.NumberStepper
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.stats.GoalSummary
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.GoalDraft
import live.bookworms.rules.GoalUnit
import live.bookworms.rules.GoalYear
import live.bookworms.rules.Words
import live.bookworms.rules.YearGoals

/** The year's goal, and in December next year's: how far along it is, with the sheet that changes it (YearGoalPanel on the iPhone). */
@Composable
internal fun YearGoalCard(stats: ReadingStats, goals: Goals) {
    /** The first year in the sheet. */
    var editing by rememberSaveable { mutableStateOf<Int?>(null) }
    val years = YearGoals.years(stats.year.year, stats.currentGoal?.let { GoalChoice(it.unit, it.target) }, stats.upcomingGoal)
    val goal = stats.currentGoal
    val next = stats.upcomingGoal
    // In December with no goal this year, the card is about next year's.
    val ahead = next.takeIf { goal == null }
    val set = goal != null || ahead?.goal != null
    TitledCard(if (ahead == null) "This year" else "Next year", end = { Change("Set a goal".takeIf { !set }, "Change your ${ahead?.year ?: stats.year.year} goal") { editing = stats.year.year } }) {
        val chosen = ahead?.goal
        when {
            goal != null -> {
                GoalSummary(goal, stats.year.year)
                if (next != null) {
                    RowDivider()
                    Beside(Modifier.fillMaxWidth()) {
                        Quiet(next.goal?.let { "${next.year} goal: ${it.text}" } ?: "${next.year} starts January 1")
                        Change("Set your ${next.year} goal".takeIf { next.goal == null }, "Change your ${next.year} goal") { editing = next.year }
                    }
                }
            }
            chosen != null -> Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("${chosen.text} in ${ahead.year}", style = Theme.display(17))
                Quiet("Your goal is set. It starts January 1.")
            }
            ahead != null -> Quiet("Pick a number of books, pages or hours for ${ahead.year}. It starts January 1, and we'll tell you if you're on pace.")
            else -> Quiet("Pick a number of books, pages or hours for the year and we'll tell you if you're on pace.")
        }
    }
    editing?.let { first -> YearGoalSheet(years.filter { it.year >= first }, goals) { editing = null } }
}

/** Sets the goals of these [years]: this one and, in December, the next (GoalEditor on the iPhone). */
@Composable
internal fun YearGoalSheet(years: List<GoalYear>, goals: Goals, close: () -> Unit) {
    // What it was opened with, also once it's saved.
    val opened = rememberSaveable(saver = keptAsText()) { years }
    var year by rememberSaveable { mutableIntStateOf(YearGoals.first(opened).year) }
    var drafts by rememberSaveable(stateSaver = keptAsText<Map<Int, GoalDraft>>()) { mutableStateOf(opened.associate { it.year to GoalDraft.of(it.goal) }) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val shown = opened.first { it.year == year }
    val draft = drafts.getValue(year)
    val change = { now: GoalDraft -> drafts = drafts + (year to now) }
    val saving = rememberSaving("year goal")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    val changed = YearGoals.toSave(drafts, year)
    /** One you're not looking at that has no number it could be saved with. */
    val missing = changed.find { it != year && drafts.getValue(it).choice == null }
    val save = { now: List<Pair<Int, GoalChoice?>> ->
        wrong = null
        saving.run { goals.setYears(now) }
    }
    AppSheet(
        "Reading goal",
        close = {
            saving.left(goals.notes::show)
            close()
        },
        done = saving.done(unsaved = drafts.values.any { it.changed }),
        action = SheetAction("Save", saving.busy, enabled = changed.all { drafts.getValue(it).choice != null }) { save(changed.map { it to drafts.getValue(it).choice }) },
    ) {
        if (opened.size > 1) Segments("Year", opened.map { it.year }, year, { it.toString() }) { year = it }
        Segments("Count the goal in", GoalUnit.entries, draft.unit, { it.label }) { change(draft.counting(it)) }
        val unit = draft.unit
        val month = draft.perMonth?.let { " About $it a month." }.orEmpty()
        FormPart((if (shown.later) "Starts January 1." else unit.hint) + month, wrong ?: missing?.let { "Your $it goal needs a number from 1 to ${Words.formatCount(drafts.getValue(it).unit.most)}." }) {
            key(year) { NumberStepper("${unit.label} in $year", draft.target, 1..unit.most, unit.step) { change(drafts.getValue(year).copy(target = it)) } }
        }
        if (shown.goal != null) {
            TextButton("Remove goal", { save(changed.filter { it != year && drafts.getValue(it).choice != null }.map { it to drafts.getValue(it).choice } + (year to null)) }, enabled = !saving.busy, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
        }
    }
}
