package live.bookworms.app.book

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.StarPicker
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.goals.planned
import live.bookworms.app.stats.SpeedLines
import live.bookworms.rules.BookWords
import live.bookworms.rules.Days
import live.bookworms.rules.Estimates
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FinishPlans
import live.bookworms.rules.FinishTimes
import live.bookworms.rules.Format
import live.bookworms.rules.Percent
import live.bookworms.rules.ReadingSpeed
import live.bookworms.rules.ReadingTimer
import live.bookworms.rules.Reviews
import live.bookworms.rules.Words

/** What a book's page can do with your copy. */
internal class BookMoves(
    val setStatus: (String) -> Unit,
    val finishToday: () -> Unit,
    val log: () -> Unit,
    /** Asks for the day it was read. */
    val finishEarlier: () -> Unit,
    /** Null while the timer is on this book: it's over the tabs then. */
    val startTimer: (() -> Unit)?,
    /** Half stars, 1 to 10. */
    val rate: (Int?) -> Unit,
    val review: () -> Unit,
    /** As a picture. A private book stays off those, so this is null for one, and until it's known. */
    val share: (() -> Unit)?,
    /** To in how many days others read it. */
    val times: () -> Unit,
)

/** Where you are with the book, and what comes next. [finishing] while that's being saved. [pace] is how quickly others got through it. */
@Composable
internal fun StateCard(state: BookState, copy: ShelfRow, moves: BookMoves, finishing: Boolean, modifier: Modifier = Modifier, pace: FinishTimes.Pace? = null) = GlassPanel(modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        val status = @Composable { StatusPill(copy.status, state.isIssue, moves) }
        when (copy.status) {
            "reading" -> {
                Reading(state, copy, status)
                pace?.let { PaceNote(it, moves.times) }
            }
            "want_to_read" -> OnYourList(copy, status)
            else -> Done(state, copy, moves.share, status)
        }
        if (state.speeds.isNotEmpty()) {
            RowDivider()
            SpeedLines(state.speeds)
        }
        if (copy.showsReview) {
            RowDivider()
            YourReview(copy, moves)
        }
        Buttons(state, copy, moves, finishing)
    }
}

@Composable
private fun Reading(state: BookState, copy: ShelfRow, status: @Composable () -> Unit) {
    val last = state.log?.firstOrNull()
    val place = BookWords.place(
        last?.page, last?.positionSeconds, copy.totalPages ?: state.details?.pageCount, copy.totalSeconds ?: state.details?.audioSeconds, copy.format == Format.Audiobook.key,
    )
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Beside {
            Figure(Percent.text(copy.percent), place)
            status()
        }
        ProgressLine(copy.percent, height = 7.dp)
        Course(state, copy)
    }
}

/** "Day 5, on course for 9 days", over what's left and when you'd be done. */
@Composable
private fun Course(state: BookState, copy: ShelfRow) {
    val left: @Composable () -> Unit = { if (state.estimate != null) Text(state.finish?.own?.let { planLine(state.estimate, copy, it.finishBy, state.today) } ?: Estimates.line(state.estimate, state.today), color = Theme.colors.inkMuted, style = Theme.footnote) }
    val course = if (state.isIssue) null else ReadingSpeed.courseLine(copy.startedOn, state.estimate?.finishDate, state.today)
    if (course == null) {
        left()
        return
    }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        TextIcon(R.drawable.flag, 20.dp, Theme.colors.accent)
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(course, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            left()
        }
    }
}

/** With a day picked, what that takes instead of when you'd be done at your pace. */
private fun planLine(estimate: FinishEstimate, copy: ShelfRow, finishBy: String, today: String): String? =
    FinishPlans.of(copy.planned, finishBy, today, average = null)?.let { "${estimate.remaining} · ${it.perDay} to finish by ${FinishPlans.date(finishBy, today)}" }

/** "41%", large, and the page beside it. */
@Composable
private fun Figure(percent: String, place: String) {
    val number = @Composable { modifier: Modifier -> Text(percent, modifier, maxLines = 1, softWrap = false, style = Theme.display(38)) }
    val page = @Composable { modifier: Modifier -> Text(place, modifier, color = Theme.colors.inkMuted, style = Theme.callout) }
    if (Theme.largeText) {
        Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            number(Modifier)
            page(Modifier)
        }
    } else {
        Row(Modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            number(Modifier.alignByBaseline())
            page(Modifier.weight(1f, fill = false).alignByBaseline())
        }
    }
}

@Composable
private fun OnYourList(copy: ShelfRow, status: @Composable () -> Unit) {
    val percent = Percent.whole(copy.percent)
    val line = if (percent < 1) "Start it whenever you're ready." else "$percent% ${if (copy.format == Format.Audiobook.key) "listened" else "read"} so far."
    Beside {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("On your list", style = Theme.display(20))
            Text(line, color = Theme.colors.inkMuted, style = Theme.callout)
        }
        status()
    }
}

@Composable
private fun Done(state: BookState, copy: ShelfRow, share: (() -> Unit)?, status: @Composable () -> Unit) {
    val finished = copy.status == "finished"
    val lines = if (finished) BookWords.finished(copy.startedOn, copy.finishedOn, state.log.orEmpty().map { Days.dayKey(it.createdAt, ZoneId.systemDefault().id) }, state.today) else null
    val title = lines?.title?.let { if (state.isIssue) it.replace("Finished", "Read") else it } ?: "Didn't finish"
    val percent = Percent.whole(copy.percent)
    val detail = when {
        lines != null -> lines.detail ?: if (state.isIssue) "In your read comics" else "In your read books"
        percent > 0 -> "Stopped at $percent%"
        else -> "Set aside"
    }
    val picture = @Composable { modifier: Modifier -> if (finished && share != null) SmallPill("Share as picture", share, modifier, icon = R.drawable.share) }
    val words = @Composable { modifier: Modifier -> Text(detail, modifier, color = Theme.colors.inkMuted, style = Theme.callout) }
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Mark(finished)
            Text(title, style = Theme.display(20))
            words(Modifier)
            status()
            picture(Modifier)
        }
    } else {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Beside {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Mark(finished)
                    Text(title, style = Theme.display(20))
                }
                status()
            }
            words(Modifier.padding(start = 48.dp))
            picture(Modifier.padding(start = 48.dp, top = 8.dp))
        }
    }
}

@Composable
private fun Mark(finished: Boolean) {
    val colors = Theme.colors
    Box(Modifier.size(36.dp).background(if (finished) colors.success.copy(alpha = 0.16f) else colors.surfaceSunken, CircleShape), contentAlignment = Alignment.Center) {
        Icon(painterResource(if (finished) R.drawable.check else R.drawable.minus), null, Modifier.size(20.dp), tint = if (finished) colors.success else colors.inkMuted)
    }
}

/** What the book is to you, and where you change it. */
@Composable
private fun StatusPill(status: String, issue: Boolean, moves: BookMoves) {
    var open by remember { mutableStateOf(false) }
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    val label = when (status) {
        "want_to_read" -> "Want to read"
        "reading" -> "Reading"
        "finished" -> if (issue) "Read" else "Finished"
        else -> "Didn't finish"
    }
    Box(Modifier.reaching()) {
        Box(
            Modifier.clickable(touches, null, onClickLabel = "Change the status", role = Role.DropdownList) { open = true }.semantics { contentDescription = "Status: $label" }.defaultMinSize(48.dp, 48.dp),
            contentAlignment = Alignment.Center,
        ) {
            OnCard {
                Row(
                    Modifier.seen().clip(CircleShape).background(Theme.card.surface).border(if (focused) 3.dp else 1.dp, if (focused) Theme.colors.focus else Theme.card.line, CircleShape)
                        .indication(touches, ripple()).padding(start = 12.dp, end = 8.dp, top = 6.dp, bottom = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(label, color = Theme.colors.ink, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                    TextIcon(R.drawable.down, 16.dp, Theme.colors.ink)
                }
            }
        }
        ChoiceMenu(open, { open = false }, statusChoices(status, issue, moves))
    }
}

private fun statusChoices(status: String, issue: Boolean, moves: BookMoves): List<Choice> {
    val done = status == "finished" || status == "did_not_finish"
    val read = if (issue) "Read" else "Finished"
    return buildList {
        if (status != "reading") add(Choice(if (done) "Reading it again" else "Reading now") { moves.setStatus("reading") })
        if (status != "want_to_read") add(Choice("Want to read") { moves.setStatus("want_to_read") })
        if (status == "finished") {
            add(Choice("Change finish date…", pick = moves.finishEarlier))
        } else {
            add(Choice("$read it today", pick = moves.finishToday))
            add(Choice("$read it before…", pick = moves.finishEarlier))
        }
        if (status != "did_not_finish") add(Choice("Didn't finish") { moves.setStatus("did_not_finish") })
    }
}

/** Your stars, which save on a tap, and what else you said about it. */
@Composable
private fun YourReview(copy: ShelfRow, moves: BookMoves) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    Beside(Modifier.fillMaxWidth(), under = 2.dp) {
        Text(if (copy.status == "finished") "Your rating" else "Rate it so far", style = Theme.callout.copy(fontWeight = FontWeight.Medium))
        StarPicker(copy.rating, "Your rating", rate = moves.rate)
    }
    val tags = Reviews.tags(copy.moods, copy.pace)
    val words = copy.review.orEmpty()
    if (tags != null) Text(tags, color = Theme.colors.inkMuted, style = Theme.footnote)
    if (words.isNotEmpty()) Text(words, color = Theme.colors.inkMuted, style = Theme.callout, maxLines = 3, overflow = TextOverflow.Ellipsis)
    SmallPill(if (words.isNotEmpty() || tags != null) "Edit review" else "Write a review", moves.review)
}

/** The two next steps. A book you're done with has none: its status leads back to reading it. */
@Composable
private fun ColumnScope.Buttons(state: BookState, copy: ShelfRow, moves: BookMoves, finishing: Boolean) {
    val finish = if (state.isIssue) "I read it" else "I finished it"
    when (copy.status) {
        "reading" -> Beside(equal = true) {
            PillButton("Log progress", moves.log)
            PillButton(finish, moves.finishToday, kind = PillKind.Secondary, working = finishing)
        }.also {
            if (!state.isIssue && moves.startTimer != null) {
                SmallPill(ReadingTimer.Words.START, moves.startTimer, Modifier.align(Alignment.CenterHorizontally), R.drawable.timer)
            }
        }
        "want_to_read" -> Beside(equal = true) {
            // Most issues are read in one sitting.
            if (state.isIssue) PillButton(finish, moves.finishToday, working = finishing) else PillButton("Start reading", { moves.setStatus("reading") })
            PillButton("Log progress", moves.log, kind = PillKind.Secondary)
        }
    }
}
