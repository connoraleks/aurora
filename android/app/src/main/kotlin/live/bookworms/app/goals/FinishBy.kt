package live.bookworms.app.goals

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.book.Day
import live.bookworms.app.book.PickDay
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.BookPicker
import live.bookworms.app.library.Outcome
import live.bookworms.app.push.alertsAreOn
import live.bookworms.rules.DailyAverage
import live.bookworms.rules.Days
import live.bookworms.rules.FinishGoal
import live.bookworms.rules.FinishPlan
import live.bookworms.rules.FinishPlans
import live.bookworms.rules.PlanCopy

/** Your books with a day to finish them by (FinishBooksPanel on the iPhone). The [books] are your library, and [open] leads to one. */
@Composable
internal fun FinishByCard(stats: ReadingStats, books: List<ShelfRow>, goals: Goals, open: (bookId: String) -> Unit) {
    var picking by rememberSaveable { mutableStateOf(false) }
    /** The copy picked, whose day is asked for once the list has closed. */
    var picked by rememberSaveable { mutableStateOf<String?>(null) }
    var editing by rememberSaveable { mutableStateOf<String?>(null) }
    // The website leaves out what's finished. What was finished a moment ago goes too.
    val dated = stats.finishGoals.mapNotNull { goal -> books.find { it.id == goal.userBookId && it.canHaveDay }?.let { goal to it } }
    val own = stats.finishGoals.filter { it.club == null }.mapTo(HashSet()) { it.userBookId }
    val free = books.filter { it.canHaveDay && it.id !in own }.sortedBy { it.status != "reading" }
    TitledCard("Finish by", end = if (free.isEmpty()) null else ({ CardAction("Pick a book", Modifier.reaching()) { picking = true } })) {
        if (dated.isEmpty()) {
            Quiet(if (free.isEmpty()) "Add a book to your library, then pick a day to finish it by." else "Pick a day for a book and see how much to read each day to get there.")
        } else {
            Lines(dated, { (goal) -> goal.userBookId + goal.club?.id }) { (goal, book) -> Dated(goal, book, stats, { open(book.bookId) }) { editing = book.id } }
        }
    }
    if (picking) {
        BookPicker("Pick a book", free, { picked = it.id }) {
            picking = false
            editing = picked
            picked = null
        }
    }
    editing?.let { id ->
        // One that left your library still says so in its sheet.
        val last = remember(id) { arrayOfNulls<ShelfRow>(1) }
        val book = books.find { it.id == id }?.also { last[0] = it } ?: last[0]
        if (book != null) FinishBySheet(book, stats.finishPlan(id), goals) { editing = null }
    }
}

@Composable
private fun Dated(goal: FinishGoal, book: ShelfRow, stats: ReadingStats, open: () -> Unit, change: () -> Unit) = Column {
    val plan = FinishPlans.of(book.planned, goal.finishBy, stats.today, stats.dailyAverage)
    OpenRow(
        book.book.title, listOf(FinishPlans.label(goal.finishBy, goal.club, stats.today)), open, chevron = false,
        under = {
            ProgressLine(book.percent, Modifier.padding(vertical = 4.dp), height = 6.dp)
            Text(FinishPlans.line(plan, goal.finishBy, stats.today), color = Theme.colors.ink, style = Theme.footnote)
        },
    ) { BookCover(book.book.title, book.book.authors.firstOrNull(), book.coverUrl, Modifier.width(48.dp).clearAndSetSemantics {}, small = true) }
    Box(Modifier.padding(start = 60.dp, bottom = 8.dp)) {
        val yours = goal.club == null
        CardAction(if (yours) "Change" else "Pick your own date", Modifier.reaching().semantics { contentDescription = "${if (yours) "Change the date" else "Pick your own date"} for ${book.book.title}" }, change)
    }
}

/** What the sheet that asks for a book's day starts from: [own], the day you picked, if you did. */
data class DayToFinish(val today: String, val average: DailyAverage, val own: FinishGoal?)

/** A club's day isn't yours. */
internal fun ReadingStats.finishPlan(shelfId: String) = DayToFinish(today, dailyAverage, finishGoals.find { it.userBookId == shelfId && it.club == null })

/** Still on the way, so it can have a day to finish it by. */
internal val ShelfRow.canHaveDay: Boolean get() = status == "reading" || status == "want_to_read"

/** This copy as a plan counts it. */
internal val ShelfRow.planned: PlanCopy get() = PlanCopy(percent, format, totalPages ?: book.pageCount, totalSeconds)

/** The day to finish a [book] by, with what that takes and whether it fits how much you read now (FinishBySheet on the iPhone). */
@Composable
internal fun FinishBySheet(book: ShelfRow, now: DayToFinish, goals: Goals, close: () -> Unit) {
    // As it was when the sheet opened, also once it's saved.
    val today = rememberSaveable { now.today }
    val had = rememberSaveable { now.own != null }
    // A day that has passed starts over, where the calendar can show it.
    var day by rememberSaveable { mutableStateOf(now.own?.finishBy?.takeIf { it >= today } ?: Days.addDays(today, 14)) }
    var remind by rememberSaveable { mutableStateOf(now.own?.remind ?: true) }
    var picking by rememberSaveable { mutableStateOf(false) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("finish ${book.id} by")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    val save = { change: suspend () -> Outcome ->
        wrong = null
        saving.run(change)
    }
    AppSheet(
        "Finish by a date",
        close = {
            saving.left(goals.notes::show)
            close()
        },
        done = saving.done(unsaved = false),
        action = SheetAction("Save", saving.busy) { save { goals.finishBy(book.id, day, remind) } },
    ) {
        Text(book.book.title, style = Theme.display(17))
        FormPart(wrong = wrong) {
            Day("Finish by", day) { picking = true }
            FinishPlans.of(book.planned, day, today, now.average)?.let { Takes(it) }
        }
        SwitchRow("Remind me if I fall behind", if (alertsAreOn()) null else "This phone can't alert you yet, so the reminder waits in your notifications.", remind, { remind = it })
        if (had) TextButton("Remove the date", { save { goals.anyDay(book.id) } }, enabled = !saving.busy, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
    }
    if (picking) PickDay(day, FinishPlans.latest(today), { picking = false }, first = today) { day = it }
}

@Composable
private fun Takes(plan: FinishPlan) = Column(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, verticalArrangement = Arrangement.spacedBy(4.dp)) {
    Text(plan.perDay, style = Theme.display(24))
    plan.note?.let { Text(it, color = if (plan.fits == true) Theme.colors.success else Theme.colors.inkMuted, style = Theme.footnote) }
}
