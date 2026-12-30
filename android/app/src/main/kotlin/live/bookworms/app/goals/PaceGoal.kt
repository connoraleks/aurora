package live.bookworms.app.goals

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.book.Day
import live.bookworms.app.book.PickDay
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.NumberStepper
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.stats.Small
import live.bookworms.rules.FinishPlans
import live.bookworms.rules.PaceGoal
import live.bookworms.rules.PaceGoals
import live.bookworms.rules.PaceUnit
import live.bookworms.rules.WeekAverage
import live.bookworms.rules.Words

/** An average day of each of the last four weeks, and the goal above it (PaceGoalPanel on the iPhone). */
@Composable
internal fun PaceGoalCard(stats: ReadingStats, goals: Goals) {
    var editing by rememberSaveable { mutableStateOf(false) }
    val goal = stats.paceGoal
    val average = stats.dailyAverage
    val unit = goal?.unit ?: PaceGoals.startingUnit(PaceUnit.entries.find { it.key == stats.dailyGoalUnit } ?: PaceUnit.Pages, average)
    val progress = goal?.let { PaceGoals.progress(it, stats.weekAverages.lastOrNull()?.of(unit) ?: 0, stats.today) }
    // One that's reached or over makes way for a new one, from what you read now.
    val running = goal?.takeIf { progress != null && !progress.reached && !progress.over }
    val start = running?.from ?: average.of(unit)
    val name = if (goal == null) "Set a goal" else "Set a new goal"
    TitledCard(
        "Read a little more",
        end = if (goal == null && start == 0) null else ({
            CardAction(if (running != null) "Change" else name, Modifier.reaching().semantics { contentDescription = if (running != null) "Change how much you read a day" else if (goal == null) "Set a goal to read a little more" else name }) { editing = true }
        }),
    ) {
        if (goal != null && progress != null) {
            Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(progress.headline, style = Theme.display(17))
                Text(progress.detail, color = if (progress.reached) Theme.colors.success else Theme.colors.inkMuted, style = Theme.footnote)
            }
            if (stats.weekAverages.isNotEmpty()) WeeksOf(stats.weekAverages, unit, goal.target, stats.today)
        } else {
            Quiet(
                if (start > 0) "You read about ${FinishPlans.amount(start, unit)} on an average day now. Aim a little higher and watch it climb, week by week."
                else "Log some reading first. This goal starts from what you read on an average day.",
            )
        }
    }
    if (editing) PaceGoalSheet(unit, start, running, had = goal != null, stats.today, goals) { editing = false }
}

/** How tall the taller of the bars and the goal's line is. */
private val TALLEST = 88.dp

/** One bar a week, this one in the accent color, with a dashed line at the goal. */
@Composable
private fun WeeksOf(weeks: List<WeekAverage>, unit: PaceUnit, target: Int, today: String) {
    val top = maxOf(target, weeks.maxOf { it.of(unit) }, 1).toFloat()
    val colors = Theme.colors
    val says = "${unit.name} a day by week: ${weeks.joinToString { "${PaceGoals.weekLabel(it.endsOn, today)} ${Words.formatCount(it.of(unit))}" }}. Your goal is ${Words.formatCount(target)}."
    Column(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = says }, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(
            // A layer of its own, so that a number can clear the line behind it.
            Modifier.fillMaxWidth().heightIn(min = TALLEST).graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawBehind {
                val at = size.height - target / top * TALLEST.toPx()
                drawLine(colors.fieldEdge, Offset(0f, at), Offset(size.width, at), 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx())))
            },
            verticalAlignment = Alignment.Bottom,
        ) {
            weeks.forEachIndexed { i, week ->
                val amount = week.of(unit)
                val now = i == weeks.lastIndex
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
                    Box(Modifier.drawBehind { drawRect(Color.Black, blendMode = BlendMode.DstOut) }.padding(horizontal = 4.dp)) { Small(Words.formatCount(amount), if (now) colors.ink else colors.inkMuted, FontWeight.SemiBold) }
                    Box(Modifier.size(36.dp, (TALLEST * (amount / top)).coerceAtLeast(3.dp)).background(if (now) colors.accent else colors.lineStrong, RoundedCornerShape(8.dp)))
                }
            }
        }
        Row {
            for (week in weeks) Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { Small(PaceGoals.weekLabel(week.endsOn, today), colors.inkMuted) }
        }
    }
}

/** How much a day, and by when (PaceGoalSheet on the iPhone). It starts [from] an average day now, or from what one was when the [running] goal was set. */
@Composable
private fun PaceGoalSheet(unit: PaceUnit, from: Int, running: PaceGoal?, had: Boolean, today: String, goals: Goals, close: () -> Unit) {
    // As it was when the sheet opened, also once it's saved. There's nowhere up from the most there is.
    val start = rememberSaveable { from.coerceAtMost(unit.most - 1) }
    val counts = rememberSaveable { unit }
    val fresh = rememberSaveable { running == null }
    val removable = rememberSaveable { had }
    var target by rememberSaveable { mutableStateOf<Int?>(running?.target ?: PaceGoals.suggestTarget(start, unit)) }
    var day by rememberSaveable { mutableStateOf(running?.endsOn ?: PaceGoals.suggestEnd(today)) }
    var picking by rememberSaveable { mutableStateOf(false) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("read more")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    val range = start + 1..counts.most
    val number = Words.formatCount(start)
    val save = { change: suspend () -> Outcome ->
        wrong = null
        saving.run(change)
    }
    AppSheet(
        "Read a little more",
        close = {
            saving.left(goals.notes::show)
            close()
        },
        done = saving.done(unsaved = false),
        action = SheetAction("Save", saving.busy, enabled = target.let { it != null && it in range }) { target?.let { save { goals.readMore(PaceGoal(counts, start, it, day)) } } },
    ) {
        FormPart(if (fresh) "You read about $number a day now." else "You started at $number a day.") {
            NumberStepper("${counts.name} a day", target, range, low = if (fresh) "Pick more than the $number you read now." else "Pick more than the $number you read when you started.") { target = it }
        }
        FormPart(wrong = wrong) { Day("By", day) { picking = true } }
        if (removable) TextButton("Remove the goal", { save { goals.dropPace() } }, enabled = !saving.busy, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
    }
    if (picking) PickDay(day, FinishPlans.latest(today), { picking = false }, first = today) { day = it }
}
