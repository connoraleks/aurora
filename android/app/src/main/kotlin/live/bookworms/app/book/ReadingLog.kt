package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.data.LogEvent
import live.bookworms.app.design.FoldRow
import live.bookworms.app.design.Question
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.rules.BookWords
import live.bookworms.rules.Days

/** Entries that show before you ask for all. */
private const val SHOWN = 3

/** Your log of a book, the latest first: closed it says where you last were. [delete] takes an entry off, once you've said so. */
@Composable
internal fun ReadingLog(entries: List<LogEvent>?, startedOn: String?, today: String, delete: (LogEvent) -> Unit) {
    val log = entries.orEmpty()
    var all by rememberSaveable { mutableStateOf(false) }
    var asking by rememberSaveable { mutableStateOf<Long?>(null) }
    FoldRow(R.drawable.clock, "Reading log", log.firstOrNull()?.let { "${it.place} on ${it.day(today)}" } ?: if (entries == null) null else "Nothing yet") {
        if (startedOn != null) Text("Started ${BookWords.shortDay(startedOn, today)}", color = Theme.colors.inkMuted, style = Theme.footnote)
        if (log.isEmpty()) {
            Text(if (entries == null) "It isn't loaded yet." else "Your log entries will show up here.", color = Theme.colors.inkMuted, style = Theme.footnote)
        } else {
            LogEntries(log, all, { all = !all }, before = { i, _ -> log.getOrNull(i + 1)?.page }, on = { it.day(today) }) { asking = it.id }
        }
    }
    asking?.let { id -> log.find { it.id == id } }?.let { entry ->
        DeleteEntry({ delete(entry) }) { asking = null }
    }
}

@Composable
internal fun DeleteEntry(delete: () -> Unit, close: () -> Unit) = Question("Delete this entry?", "Delete", delete, message = "It comes off your reading log, with its note.", close = close)

/** The first few entries, and a way to [all] of them: each with the page [before] it and when it was [on]. */
@Composable
internal fun LogEntries(log: List<LogEvent>, all: Boolean, turn: () -> Unit, before: (at: Int, LogEvent) -> Int?, on: (LogEvent) -> String, delete: (LogEvent) -> Unit) = Column {
    (if (all) log else log.take(SHOWN)).forEachIndexed { i, entry ->
        if (i > 0) RowDivider()
        key(entry.id) { Entry(entry, before(i, entry), on(entry)) { delete(entry) } }
    }
    if (log.size > SHOWN) ShowAll(all, log.size, turn)
}

/** The way to the rest of a list, and back. */
@Composable
internal fun ShowAll(all: Boolean, count: Int, turn: () -> Unit) =
    TextButton(if (all) "Show fewer" else "Show all $count", turn, color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))

private val LogEvent.place: String get() = BookWords.logged(page, positionSeconds, percent)

/** Your own day, which may not be the database's. */
private fun LogEvent.day(today: String) = BookWords.shortDay(Days.dayKey(createdAt, ZoneId.systemDefault().id), today)

@Composable
private fun Entry(entry: LogEvent, pageBefore: Int?, day: String, delete: () -> Unit) {
    val what = @Composable { modifier: Modifier ->
        Column(modifier, verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(entry.place, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            BookWords.logSummary(entry.percent, entry.page, pageBefore, entry.positionSeconds != null, entry.chapter, entry.minutes)?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
            entry.note?.ifEmpty { null }?.let { Text(it, color = Theme.colors.ink, style = Theme.footnote) }
        }
    }
    val rest = @Composable { modifier: Modifier ->
        Row(modifier, horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.End), verticalAlignment = Alignment.CenterVertically) {
            Text(day, color = Theme.colors.inkMuted, style = Theme.footnote)
            TextButton("Delete", delete, Modifier.reaching().semantics { contentDescription = "Delete this entry" }, color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        }
    }
    if (Theme.largeText) {
        Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            what(Modifier)
            rest(Modifier.fillMaxWidth())
        }
    } else {
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            what(Modifier.weight(1f))
            rest(Modifier)
        }
    }
}
