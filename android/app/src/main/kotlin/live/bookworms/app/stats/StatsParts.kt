package live.bookworms.app.stats

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Overline
import live.bookworms.app.design.Theme
import live.bookworms.rules.DayActivity
import live.bookworms.rules.Days
import live.bookworms.rules.GoalPace
import live.bookworms.rules.ReadingDays

/** How high a chart is. What's written on it takes more of that when it's larger. */
@Composable
internal fun Modifier.chart(height: Dp) = height(height * LocalDensity.current.fontScale.coerceIn(1f, 1.5f))

/** As low as it goes beside another card. What height is left there goes to it. */
val WEEK_LEAST = 92.dp

/**
 * The last seven days (WeekBars on the iPhone): a bar for each, with what was read over it, and
 * today's marked. The colors span the whole chart, so only the best day reaches the gold. With
 * [open] each day is a button.
 */
@Composable
fun WeekBars(days: List<DayActivity>, today: String, modifier: Modifier = Modifier.chart(140.dp), open: ((day: String) -> Unit)? = null) {
    val most = days.maxOfOrNull { it.effort }?.takeIf { it > 0 } ?: 1.0
    Row(modifier.fillMaxWidth()) {
        for (day in days) {
            // Without a page count or a length only the share or the time is known.
            val read = if (day.pages == 0 && day.seconds == 0 && day.wasRead) day.short else ReadingDays.amount(day.pages, day.seconds)
            val says = "${Days.text(day.date, "EEEE")}: $read"
            Day(
                day, (day.effort / most).toFloat(), day.date == today,
                // What it says takes the place of the amount and the letter.
                Modifier.weight(1f).fillMaxHeight().then(if (open == null) Modifier else Modifier.clip(DayShape).clickable(onClickLabel = "Open this day in your reading history", role = Role.Button) { open(day.date) })
                    .clearAndSetSemantics { contentDescription = says },
            )
        }
    }
}

private val DayShape = RoundedCornerShape(12.dp)
internal val BarShape = RoundedCornerShape(topStart = 6.dp, topEnd = 6.dp, bottomStart = 3.dp, bottomEnd = 3.dp)
private val BarWidth = 28.dp

@Composable
private fun Day(day: DayActivity, share: Float, isToday: Boolean, modifier: Modifier) = Box(modifier, contentAlignment = Alignment.Center) {
    val colors = Theme.colors
    if (isToday) Box(Modifier.widthIn(max = 52.dp).fillMaxSize().background(colors.surfaceSunken.copy(alpha = colors.surfaceSunken.alpha * 0.6f), DayShape))
    Column(Modifier.fillMaxSize().padding(top = 4.dp, bottom = 6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.weight(1f).fillMaxWidth(), Arrangement.spacedBy(4.dp, Alignment.Bottom), Alignment.CenterHorizontally) {
            if (day.wasRead) {
                Small(day.short, if (isToday) colors.ink else colors.inkMuted, if (isToday) FontWeight.SemiBold else FontWeight.Normal)
                // Its own part of colors that span the chart.
                val aurora = colors.aurora.reversed()
                Box(
                    Modifier.width(BarWidth).heightIn(min = 6.dp).fillMaxHeight(share).clip(BarShape)
                        .drawBehind { drawRect(Brush.verticalGradient(aurora, startY = size.height, endY = size.height - size.height / share.coerceAtLeast(0.01f))) },
                )
            } else {
                Box(Modifier.size(BarWidth, 4.dp).background(colors.surfaceSunken, CircleShape))
            }
        }
        Spacer(Modifier.height(6.dp))
        Small(Days.text(day.date, "EEEEE"), if (isToday) colors.accent else colors.inkMuted, if (isToday) FontWeight.Bold else FontWeight.Normal)
    }
}

/** A few characters on a chart, which get smaller before they'd run into those beside them. */
@Composable
internal fun Small(words: String, color: Color, weight: FontWeight = FontWeight.Normal) = BasicText(
    words, style = Theme.footnote.copy(color = color, fontSize = 11.sp, lineHeight = 14.sp, fontWeight = weight, fontFeatureSettings = "tnum"), maxLines = 1, softWrap = false,
    autoSize = TextAutoSize.StepBased(with(LocalDensity.current) { 8.dp.toSp() }, 11.sp, 0.5.sp),
)

/** A ring that fills toward a goal, with a few characters in it. */
@Composable
fun GoalRing(share: Float, words: String, size: Dp = 56.dp, line: Dp = 6.dp, style: TextStyle = Theme.footnote, color: Brush = Brush.linearGradient(Theme.colors.aurora)) {
    val track = Theme.colors.surfaceSunken
    Box(
        Modifier.size(size).drawBehind {
            val width = line.toPx()
            val at = Offset(width / 2, width / 2)
            val within = Size(this.size.width - width, this.size.height - width)
            drawArc(track, 0f, 360f, false, at, within, style = Stroke(width))
            if (share > 0) drawArc(color, -90f, 360 * share.coerceAtMost(1f), false, at, within, style = Stroke(width, cap = StrokeCap.Round))
        },
        contentAlignment = Alignment.Center,
    ) {
        // The ring keeps its size, so its words stop growing where they'd touch it.
        BasicText(
            words, Modifier.padding(horizontal = line + 3.dp), style = style.copy(color = Theme.colors.ink, fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"), maxLines = 1, softWrap = false,
            autoSize = TextAutoSize.StepBased(with(LocalDensity.current) { 8.dp.toSp() }, style.fontSize, 0.5.sp),
        )
    }
}

/** "3 of 24 books in 2026", with a ring and how that's going. */
@Composable
fun GoalSummary(goal: GoalPace, year: Int, modifier: Modifier = Modifier, ring: Dp = 56.dp) {
    val words = @Composable { room: Modifier ->
        Column(room, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("${goal.count} in $year", style = Theme.display(17))
            Text(goal.words, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
    val round = @Composable { GoalRing(goal.percent / 100f, "${goal.percent}%", ring) }
    if (Theme.largeText) {
        Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            round()
            words(Modifier)
        }
    } else {
        Row(modifier, horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            round()
            words(Modifier.weight(1f))
        }
    }
}

/** A number, what it counts, and a [hint] under it. */
@Composable
fun StatTile(name: String, value: String, hint: String?, modifier: Modifier = Modifier) = GlassPanel(modifier.semantics(mergeDescendants = true) {}, corner = 20.dp, padding = 16.dp) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        // On one line, so the numbers of a row of tiles stand at the same height.
        Overline(name, shrinks = true)
        Number(value, 30)
        if (hint != null) Text(hint, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

/** A number that gets smaller before it would run out of its card. */
@Composable
internal fun Number(value: String, size: Int) {
    val style = Theme.display(size)
    BasicText(value, style = style.copy(color = Theme.colors.ink, fontFeatureSettings = "tnum"), maxLines = 1, softWrap = false, autoSize = TextAutoSize.StepBased(style.fontSize * 0.5f, style.fontSize, 1.sp))
}

/** How dark a day is, from 0, nothing read, to 4: in the year of squares, and in a month of your history. */
@Composable
fun shade(level: Int): Color = when (level) {
    0 -> Theme.colors.surfaceSunken
    1 -> Theme.colors.accent.copy(alpha = 0.25f)
    2 -> Theme.colors.accent.copy(alpha = 0.45f)
    3 -> Theme.colors.accent.copy(alpha = 0.7f)
    else -> Theme.colors.accent
}

private val Square = 12.dp
private val SquareGap = 3.dp

/** A year of days, a column a week. It begins at its end, where today is. */
@Composable
fun YearOfSquares(weeks: List<List<ReadingStats.Cell>>, modifier: Modifier = Modifier) = Column(
    modifier.clearAndSetSemantics {
        contentDescription = "Reading activity over the last year"
        stateDescription = ReadingDays.daysRead(weeks.sumOf { week -> week.count { !it.future && it.day != null } })
    },
    Arrangement.spacedBy(8.dp), Alignment.End,
) {
    val shades = List(5) { shade(it) }
    val rows = weeks.maxOfOrNull { it.size } ?: 0
    Box(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState(Int.MAX_VALUE))) {
        Canvas(Modifier.size((Square + SquareGap) * weeks.size - SquareGap, (Square + SquareGap) * rows - SquareGap)) {
            val step = (Square + SquareGap).toPx()
            weeks.forEachIndexed { x, week ->
                week.forEachIndexed { y, cell -> if (!cell.future) drawRoundRect(shades[cell.level.coerceIn(0, 4)], Offset(x * step, y * step), Size(Square.toPx(), Square.toPx()), CornerRadius(3.dp.toPx())) }
            }
        }
    }
    ShadeLegend()
}

/** What the shades of a day mean. */
@Composable
fun ShadeLegend(modifier: Modifier = Modifier) = Row(modifier.clearAndSetSemantics {}, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
    Small("Less", Theme.colors.inkMuted)
    for (level in 0..4) Box(Modifier.size(Square).background(shade(level), RoundedCornerShape(3.dp)))
    Small("More", Theme.colors.inkMuted)
}

/** What was finished in each month of the year. [through] is this month, counted from 0. */
@Composable
fun MonthBars(finished: List<Int>, through: Int, modifier: Modifier = Modifier) {
    val most = (finished.maxOrNull() ?: 0).coerceAtLeast(1)
    val colors = Theme.colors
    Row(
        modifier.fillMaxWidth().chart(110.dp).clearAndSetSemantics {
            contentDescription = "Books finished each month"
            stateDescription = ReadingDays.months(finished, through)
        },
        Arrangement.spacedBy(6.dp),
    ) {
        finished.forEachIndexed { month, books ->
            Column(Modifier.weight(1f).fillMaxHeight(), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp, Alignment.Bottom), Alignment.CenterHorizontally) {
                    if (books > 0) Small("$books", colors.inkMuted)
                    val height = if (books > 0) Modifier.heightIn(min = 10.dp).fillMaxHeight(books / most.toFloat()) else Modifier.height(4.dp)
                    Box(Modifier.widthIn(max = BarWidth).fillMaxWidth().then(height).alpha(if (month > through) 0.4f else 1f).background(if (books > 0) colors.accent else colors.surfaceSunken, CircleShape))
                }
                Small("JFMAMJJASOND".substring(month, month + 1), if (month == through) colors.ink else colors.inkMuted, if (month == through) FontWeight.SemiBold else FontWeight.Normal)
            }
        }
    }
}
