package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.first
import live.bookworms.app.auth.takesFocus
import live.bookworms.app.book.Day
import live.bookworms.app.book.PickDay
import live.bookworms.app.data.ClubBook
import live.bookworms.app.design.Beside
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.ClubBooks
import live.bookworms.rules.FinishPlans

/** A darker panel inside a card, for the one thing to decide in it. */
@Composable
internal fun SunkenPanel(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) = RoundedCornerShape(18.dp).let { shape ->
    Column(modifier.fillMaxWidth().background(Theme.colors.surfaceSunken, shape).border(1.dp, Theme.colors.line, shape).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp), content = content)
}

/**
 * "Start Emma now?", under the [book] it's about (StartQuestion on the iPhone): what the club reads
 * ends for everyone, so it asks first, and by which day the new one is to be finished with it.
 */
@Composable
internal fun StartQuestion(book: ClubBook, current: ClubBook?, today: String, starting: Boolean, start: (day: String?) -> Unit, close: () -> Unit) {
    val title = book.book.title
    val asked = ClubBooks.startQuestion(title, current?.book?.title)
    var day by rememberSaveable { mutableStateOf(ClubBooks.firstDay(book.finishBy, today)) }
    var dated by rememberSaveable { mutableStateOf(true) }
    var picking by rememberSaveable { mutableStateOf(false) }
    val place = remember { BringIntoViewRequester() }
    var size by remember { mutableStateOf(IntSize.Zero) }
    // The tab bar lies over the page's end.
    val foot = with(LocalDensity.current) { (LocalPageRoom.current.calculateBottomPadding() + 12.dp).toPx() }
    LaunchedEffect(place) {
        snapshotFlow { size }.first { it != IntSize.Zero }.let { place.bringIntoView(Rect(0f, 0f, it.width.toFloat(), it.height + foot)) }
    }
    SunkenPanel(Modifier.bringIntoViewRequester(place).onSizeChanged { size = it }) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(asked.question, Modifier.takesFocus().focusable().semantics { heading() }, style = Theme.display(20))
            asked.detail?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
        }
        RowDivider()
        if (dated) {
            Day("Finish $title by", day) { picking = true }
            SmallPill("No date", { dated = false })
        } else Beside(Modifier.fillMaxWidth()) {
            Text("No date", color = Theme.colors.inkMuted, style = Theme.callout)
            SmallPill("Set a date", { dated = true }, says = "Set a day to finish $title by")
        }
        RowDivider()
        Text(ClubBooks.START_TELLS, color = Theme.colors.inkMuted, style = Theme.footnote)
        Beside(Modifier.fillMaxWidth(), equal = true) {
            PillButton("Start $title", { start(day.takeIf { dated }) }, working = starting)
            PillButton(ClubBooks.NOT_YET, close, kind = PillKind.Secondary, enabled = !starting)
        }
    }
    if (picking) PickDay(day, FinishPlans.latest(today), { picking = false }, first = today) { day = it }
}
