package live.bookworms.app.search

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.LocalDate
import kotlinx.coroutines.launch
import live.bookworms.app.book.Day
import live.bookworms.app.book.PickDay
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.key
import live.bookworms.app.shell.LongPage
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Comics
import live.bookworms.rules.Words

/**
 * A comic's run: all of it into your library at once, or an issue at a time (the series in
 * BookSearchSheet on the iPhone).
 */
@Composable
fun SeriesPage(model: SeriesModel, adding: Adding, notes: Notes, back: () -> Unit) {
    val series = model.series
    val now by model.state.collectAsStateWithLifecycle()
    var opened by rememberSaveable(stateSaver = IssueSaver) { mutableStateOf(null) }
    val issues = now.issues.orEmpty()
    LongPage(back, series.name, width = 640.dp, gap = 0.dp, again = { model.load().join() }) {
        item("facts") {
            Text(Comics.seriesLine(series), Modifier.fillMaxWidth().padding(bottom = 16.dp), color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.callout)
        }
        if (issues.size > 1) item("whole") { WholeSeries(series, now, adding, Modifier.padding(bottom = 16.dp)) }
        itemsIndexed(issues, { _, it -> it.metronId }) { i, issue ->
            if (i > 0) RowDivider()
            IssueLine(issue, now.inTrades[issue.metronId]) { opened = issue }
        }
        when {
            now.loading -> item("loading") { Waiting("Loading issues") }
            now.failed != null && issues.isEmpty() -> item("failed") {
                EmptyNote("No issues to show", now.failed.orEmpty()) { SmallPill("Try again", { model.load() }) }
            }
            now.issues?.isEmpty() == true -> item("none") { EmptyNote("No issues yet", "Metron has no issues of this series.") }
            now.hasMore -> item("more") {
                Column(Modifier.fillMaxWidth().padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    now.failed?.let { Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Assertive }, color = Theme.colors.danger, style = Theme.callout) }
                    PillButton("More issues", model::more, kind = PillKind.Secondary)
                }
            }
        }
        item("foot") {
            Column(Modifier.padding(top = 20.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (issues.isNotEmpty()) SmallPrint("Only read part of it? Add the last issue you read, then use “Mark earlier issues read” on its page.")
                SmallPrint("Comic details from Metron, the open comic database.")
            }
        }
    }
    opened?.let { ComicSheet(it, adding, notes, now.inTrades[it.metronId]) { opened = null } }
}

/** The whole run in one step, for someone who has read it, or means to. */
@Composable
private fun WholeSeries(series: ComicSeries, now: SeriesNow, adding: Adding, modifier: Modifier) = TitledCard("Add the whole series", modifier) {
    val today = remember { LocalDate.now().toString() }
    var dated by rememberSaveable { mutableStateOf(false) }
    var day by rememberSaveable { mutableStateOf(today) }
    var picking by rememberSaveable { mutableStateOf(false) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    var asked by rememberSaveable { mutableStateOf<String?>(null) }
    val busy = series.key in adding.busy.collectAsStateWithLifecycle().value
    val scope = rememberCoroutineScope()
    fun add(status: String) {
        wrong = null
        asked = status
        scope.launch { (adding.addSeries(series, status, day = day.takeIf { dated && status == "finished" }) as? Outcome.Failed)?.let { wrong = it.words } }
    }
    val all = now.count(series)?.let { "All ${Words.formatCount(it)} ${Comics.units(series.kind, it)}" } ?: "Every one"
    Hint("$all in one step. Ones already in your library stay as they are.")
    // Said before, so a story read in a trade isn't logged again as issues.
    Comics.tradeNote(now.issues.orEmpty(), now.inTrades)?.let { Text(it, style = Theme.callout) }
    FormPart(wrong = wrong) {
        SwitchRow("Finished on a date", null, dated, { dated = it })
        if (dated) Day("Finished on", day) { picking = true }
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PillButton("I've read them all", { add("finished") }, enabled = !busy, working = busy && asked == "finished")
        PillButton("Want to read them all", { add("want_to_read") }, kind = PillKind.Secondary, enabled = !busy, working = busy && asked == "want_to_read")
    }
    if (picking) PickDay(day, today, { picking = false }) { day = it }
}
