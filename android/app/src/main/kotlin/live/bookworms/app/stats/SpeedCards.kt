package live.bookworms.app.stats

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.search.LibraryLine
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.QuickRead
import live.bookworms.rules.ReadingSpeed
import live.bookworms.rules.Words

/** Beside anything about your speed: nobody else sees it. */
@Composable
private fun OnlyYou(modifier: Modifier = Modifier) = Row(modifier, horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
    TextIcon(R.drawable.lock, 14.dp, Theme.colors.inkMuted)
    Text("Only you", color = Theme.colors.inkMuted, maxLines = 1, softWrap = false, style = Theme.footnote)
}

/** "43", or "about 62" with the word small, for an estimate. */
@Composable
private fun SpeedNumber(speed: BookSpeed, size: Int, modifier: Modifier = Modifier) = Text(
    buildAnnotatedString {
        if (speed.estimated) withStyle(SpanStyle(fontSize = 0.6.em)) { append("about ") }
        append(Words.formatCount(ReadingSpeed.pagesAnHour(speed)))
    },
    modifier, maxLines = 1, softWrap = false, style = Theme.display(size).copy(fontFeatureSettings = "tnum"),
)

/** Pages an hour on a book you finished, by eye and by ear when you did both. */
@Composable
internal fun SpeedLines(speeds: List<BookSpeed>) {
    val lines = @Composable { modifier: Modifier ->
        Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            for (speed in speeds) {
                Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    val says = if (speed.listening || speeds.size > 1) ReadingSpeed.label(speed.listening, speed.speed) else "pages an hour"
                    val label = @Composable { room: Modifier -> Text(says, room, style = Theme.callout) }
                    if (Theme.largeText) {
                        SpeedNumber(speed, 26)
                        label(Modifier)
                    } else {
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            SpeedNumber(speed, 26, Modifier.alignByBaseline())
                            label(Modifier.weight(1f, fill = false).alignByBaseline())
                        }
                    }
                    Text(ReadingSpeed.detail(speed), color = Theme.colors.inkMuted, style = Theme.footnote)
                }
            }
        }
    }
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            lines(Modifier)
            OnlyYou()
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            lines(Modifier.weight(1f))
            OnlyYou(Modifier.padding(top = 8.dp))
        }
    }
}

/** Your speed over all your books, then book by book. [open]s a book's page. */
@Composable
internal fun YourSpeedCard(speeds: List<BookSpeed>, open: (String) -> Unit) = TitledCard("Your speed", end = { OnlyYou() }) {
    val overall = ReadingSpeed.overall(speeds)
    val both = listOfNotNull(overall.reading, overall.listening)
    if (both.isEmpty()) {
        Hint(ReadingSpeed.NOTHING_YET)
        return@TitledCard
    }
    Few { room ->
        for (speed in both) {
            Column(room.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                SpeedNumber(speed, 34)
                Hint(ReadingSpeed.label(speed.listening, speed.speed))
            }
        }
    }
    // One scale for both lists, so a bar means the same in each.
    val most = speeds.maxOf(ReadingSpeed::pagesAnHour).coerceAtLeast(1)
    val (heard, read) = speeds.partition { it.listening }
    ByBook("By book, reading", read, most, open)
    ByBook("By book, listening", heard, most, open)
}

@Composable
private fun ByBook(title: String, speeds: List<BookSpeed>, most: Int, open: (String) -> Unit) {
    if (speeds.isEmpty()) return
    RowDivider()
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        Lines(speeds.take(ReadingSpeed.BOOKS), { it.bookId }) { speed ->
            Column(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) { open(speed.bookId) }.heightIn(min = 48.dp).padding(vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(speed.title, Modifier.weight(1f).alignByBaseline(), maxLines = if (Theme.largeText) 3 else 1, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
                    Text(ReadingSpeed.value(speed), Modifier.alignByBaseline(), maxLines = 1, softWrap = false, style = Theme.display(16).copy(fontFeatureSettings = "tnum"))
                }
                ProgressLine(ReadingSpeed.pagesAnHour(speed) * 100.0 / most, height = 6.dp, fill = SolidColor(Theme.colors.accent))
                Text(ReadingSpeed.detail(speed), color = Theme.colors.inkMuted, style = Theme.footnote)
            }
        }
    }
}

/** Your own finished books by pages a day. [copy] is yours of a book, once this phone knows it. */
@Composable
internal fun QuickestReadsCard(reads: List<QuickRead>, copy: (String) -> ShelfRow?, open: (String) -> Unit) = TitledCard("Quickest reads") {
    Hint(ReadingSpeed.QUICKEST)
    Lines(reads, { it.bookId }) { read ->
        LibraryLine(read.title, emptyList(), read.coverUrl, listOf(ReadingSpeed.quick(read)), copy(read.bookId), under = {
            Text(ReadingSpeed.aDay(read), style = Theme.display(16).copy(fontFeatureSettings = "tnum"))
        }) { open(read.bookId) }
    }
}
