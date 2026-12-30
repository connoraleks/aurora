package live.bookworms.app.stats

import android.text.format.DateFormat
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.util.Date
import kotlin.math.roundToInt
import live.bookworms.app.R
import live.bookworms.app.book.DeleteEntry
import live.bookworms.app.book.LogEntries
import live.bookworms.app.data.ReadingHistory
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.emptyPlace
import live.bookworms.app.home.twoColumns
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.search.LibraryLine
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Days
import live.bookworms.rules.HistoryCalendar
import live.bookworms.rules.StreakFix

/** Your reading, day by day (HistoryView on the iPhone): a month as a calendar, and the day you picked with its books and what you logged. */
@Composable
fun HistoryPage(model: HistoryModel, shelf: ShelfModel, book: (bookId: String) -> Unit, back: () -> Unit) {
    val now by model.now.collectAsStateWithLifecycle()
    // It may be the first page after Android closed the app.
    val life = LocalLifecycleOwner.current
    LaunchedEffect(shelf, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.load() } }
    var asking by rememberSaveable { mutableStateOf<Long?>(null) }
    SubPage(back, "Reading history", 1100.dp, again = model::refresh) {
        val month = @Composable { room: Modifier -> Month(now, model, room) }
        val day = @Composable { room: Modifier -> Day(now, shelf, model::retry, book, { asking = it }, room) }
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            if (twoColumns(maxWidth + 40.dp, Theme.largeText)) {
                Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                    month(Modifier.weight(1f))
                    day(Modifier.weight(1f))
                }
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
                    month(Modifier.fillMaxWidth())
                    day(Modifier.fillMaxWidth())
                }
            }
        }
    }
    asking?.let { entry ->
        val of = now.day?.books?.find { book -> book.entries.any { it.id == entry } }
        if (of != null) DeleteEntry({ model.delete(of.userBookId, entry) }) { asking = null }
    }
    now.problem?.let { Problem(it, model::told) }
}

@Composable
private fun Month(now: HistoryModel.State, model: HistoryModel, modifier: Modifier) = GlassPanel(modifier, padding = 12.dp) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        MonthHead(now, model)
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Week(Modifier.clearAndSetSemantics {}) {
                for (letter in "MTWTFSS") Text("$letter", color = Theme.colors.inkFaint, textAlign = TextAlign.Center, style = Theme.footnote.copy(fontSize = 11.sp, lineHeight = 14.sp))
            }
            for (week in HistoryCalendar.weeks(now.month)) Week {
                for (date in week) if (date == null) Box(Modifier) else DaySquare(date, now) { model.pick(date) }
            }
        }
        Column(Modifier.padding(horizontal = INSET).padding(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            RowDivider()
            Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                // Its line is held, so the card doesn't grow when the month comes.
                Text(now.history?.readingDays.orEmpty(), color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                now.history?.summary?.ifEmpty { null }?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
            }
            ShadeLegend(Modifier.align(Alignment.End))
        }
    }
}

/** The month, a way back to today, and the arrows. In large text the month has a line of its own. */
@Composable
private fun MonthHead(now: HistoryModel.State, model: HistoryModel) {
    val name = @Composable { room: Modifier ->
        val style = Theme.display(20)
        // It gets smaller before it's cut short, so nothing moves when "Today" comes beside it.
        BasicText(
            HistoryCalendar.monthTitle(now.month), room.semantics { heading() }, style = style.copy(color = Theme.colors.ink), maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis,
            autoSize = TextAutoSize.StepBased(style.fontSize * 0.6f, style.fontSize, 0.5.sp),
        )
    }
    val moves = @Composable {
        if (!now.atToday) TextButton("Today", model::toToday, Modifier.padding(horizontal = 8.dp), color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        Arrow("Previous month", now.before, model::show, Modifier.rotate(180f))
        Arrow("Next month", now.after, model::show)
    }
    if (Theme.largeText) {
        Column(Modifier.padding(start = INSET)) {
            name(Modifier.fillMaxWidth())
            Row(Modifier.fillMaxWidth(), Arrangement.End, Alignment.CenterVertically) { moves() }
        }
    } else {
        Row(Modifier.fillMaxWidth().padding(start = INSET), verticalAlignment = Alignment.CenterVertically) {
            name(Modifier.weight(1f))
            moves()
        }
    }
}

/** With no month that way it stays in its place, dimmed. */
@Composable
private fun Arrow(name: String, to: String?, show: (month: String) -> Unit, turned: Modifier = Modifier) = Box(
    Modifier.size(48.dp).alpha(if (to == null) 0.3f else 1f).clip(CircleShape).clickable(enabled = to != null, role = Role.Button) { to?.let(show) }
        .semantics { contentDescription = if (to == null) name else "$name, ${HistoryCalendar.monthTitle(to)}" },
    contentAlignment = Alignment.Center,
) {
    Box(Modifier.size(32.dp).background(Theme.card.surface, CircleShape).border(1.dp, Theme.colors.line, CircleShape), contentAlignment = Alignment.Center) {
        Icon(painterResource(R.drawable.forward), null, turned.size(20.dp), tint = Theme.colors.inkMuted)
    }
}

private val SQUARE = 30.dp

/** How far the first and the last square stand from the edges, and with them the month's name and what it adds up to. */
private val INSET = 8.dp

/** Seven days across. Each reaches halfway to its neighbors, so a finger can't fall between two. */
@Composable
private fun Week(modifier: Modifier = Modifier, days: @Composable () -> Unit) = Layout(days, modifier) { parts, room ->
    val first = (INSET + SQUARE / 2).toPx()
    val step = (room.maxWidth - 2 * first) / 6
    val placed = parts.map { it.measure(Constraints.fixedWidth(step.roundToInt())) }
    layout(room.maxWidth, placed.maxOf { it.height }) { placed.forEachIndexed { i, day -> day.placeRelative((first + step * i - step / 2).roundToInt(), 0) } }
}

/** A day: its number over a square that's darker the more was read. The picked one has a ring around it, one marked as read afterwards a dashed edge, and one to come only an outline. */
@Composable
private fun DaySquare(date: String, now: HistoryModel.State, pick: () -> Unit) {
    val colors = Theme.colors
    val day = now.history?.day(date)
    val toCome = date > now.today
    val isToday = date == now.today
    val picked = date == now.picked
    val says = StreakFix.long(date) + (day?.summary ?: if (now.history == null) null else "Nothing logged")?.let { ": $it" }.orEmpty()
    Column(
        (if (toCome) Modifier.clearAndSetSemantics {} else Modifier.clip(RoundedCornerShape(12.dp)).selectable(picked, onClick = pick).clearAndSetSemantics { contentDescription = says })
            .heightIn(min = 48.dp).padding(vertical = 5.dp),
        Arrangement.spacedBy(5.dp), Alignment.CenterHorizontally,
    ) {
        Text(
            Days.text(date, "d"), softWrap = false,
            color = if (toCome) colors.inkFaint.copy(alpha = colors.inkFaint.alpha * 0.6f) else if (isToday) colors.accent else if (picked) colors.ink else colors.inkMuted,
            style = Theme.footnote.copy(fontSize = 12.sp, lineHeight = 16.sp, fontWeight = if (isToday || picked) FontWeight.SemiBold else FontWeight.Normal, fontFeatureSettings = "tnum"),
        )
        val shape = RoundedCornerShape(8.dp)
        val face = when {
            toCome -> Modifier.border(1.dp, colors.line, shape)
            day?.fixed == true -> Modifier.emptyPlace(8.dp, colors.accent.copy(alpha = 0.7f))
            else -> Modifier.background(shade(day?.level ?: 0), shape)
        }
        val ring = if (!picked) Modifier else Modifier.drawBehind {
            // In the middle of its own line, three away from the square.
            val by = 3.dp.toPx()
            drawRoundRect(colors.ink, Offset(-by, -by), Size(size.width + 2 * by, size.height + 2 * by), CornerRadius(11.dp.toPx()), Stroke(2.dp.toPx()))
        }
        Box(Modifier.size(SQUARE).then(ring).then(face))
    }
}

/** The day you picked: what it adds up to, each book, and what you logged of it. */
@Composable
private fun Day(now: HistoryModel.State, shelf: ShelfModel, retry: () -> Unit, open: (bookId: String) -> Unit, delete: (entry: Long) -> Unit, modifier: Modifier) = Column(modifier, verticalArrangement = Arrangement.spacedBy(16.dp)) {
    val books by shelf.books.collectAsStateWithLifecycle()
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(HistoryCalendar.dayTitle(now.picked, now.today), Modifier.semantics { heading() }, style = Theme.display(22))
        if (now.history != null) Hint(now.day?.summary ?: if (now.atToday) "Nothing logged yet today" else "Nothing logged")
    }
    if (now.failed) {
        Hint("Couldn't load this month. Check your connection and try again.", Modifier.semantics { liveRegion = LiveRegionMode.Polite })
        PillButton("Try again", retry, kind = PillKind.Secondary)
    } else if (now.history == null) {
        Waiting("Loading this month")
    }
    for (book in now.day?.books.orEmpty()) key(now.picked, book.userBookId) { DayBook(book, books?.find { it.id == book.userBookId }, { open(book.bookId) }, delete) }
}

@Composable
private fun DayBook(book: ReadingHistory.Book, row: ShelfRow?, open: () -> Unit, delete: (entry: Long) -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    val time = DateFormat.getTimeFormat(LocalContext.current)
    var all by rememberSaveable { mutableStateOf(false) }
    Column {
        LibraryLine(book.title, emptyList(), book.coverUrl, listOf(book.summary), row, open = open)
        RowDivider(Modifier.padding(top = 8.dp))
        LogEntries(book.entries, all, { all = !all }, before = { _, entry -> entry.pageBefore }, on = { time.format(Date.from(Days.instant(it.createdAt))) }) { delete(it.id) }
    }
}
