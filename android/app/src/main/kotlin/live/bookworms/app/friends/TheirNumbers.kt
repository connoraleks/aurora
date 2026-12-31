package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import kotlinx.serialization.Serializable
import live.bookworms.app.data.TheirGoal
import live.bookworms.app.data.TheirReading
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.stats.GoalRing
import live.bookworms.app.stats.Number
import live.bookworms.app.stats.NumbersTeaserRows
import live.bookworms.app.stats.NumbersWords
import live.bookworms.app.stats.number
import live.bookworms.rules.BigNumber
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.Words

/** Whose books in numbers a page is about. */
@Serializable
data class NumbersReader(val id: String, val firstName: String)

private val Edge = 6.dp

/**
 * The numbers under a name, each over its word or two: in one line where they fit, else two by two
 * (BigNumbers on the iPhone). One that [opens][BigNumber.opens] something leads to the books it counts.
 */
@Composable
internal fun BigNumbers(numbers: List<BigNumber>, open: (BigNumber.Opens) -> Unit) = Layout({
    for (number in numbers) {
        val opens = number.opens
        Column(Modifier.number("${Words.formatCount(number.value)} ${number.label}", opens?.let { { open(it) } }, "open the books").widthIn(min = 48.dp).heightIn(min = 48.dp).padding(horizontal = Edge), Arrangement.Center) {
            Number(Words.formatCount(number.value), 24)
            Text(number.label, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
}, Modifier.fillMaxWidth()) { cells, room ->
    // What a finger can hit reaches past the words, which stand in line with the rest of the card.
    val edge = Edge.roundToPx()
    val gap = 22.dp.roundToPx() - 2 * edge
    val wants = cells.map { it.maxIntrinsicWidth(Constraints.Infinity) }
    val across = if (wants.sum() + gap * (cells.size - 1) <= room.maxWidth) cells.size else 2
    val half = (room.maxWidth - gap) / 2
    val rows = cells.mapIndexed { i, cell -> cell.measure(Constraints(maxWidth = if (across == cells.size) wants[i] else half)) }.chunked(across)
    val under = 8.dp.roundToPx()
    layout(room.maxWidth, rows.sumOf { row -> row.maxOf { it.height } } + under * (rows.size - 1)) {
        var y = 0
        for (row in rows) {
            var x = 0
            for (cell in row) {
                cell.placeRelative(x - edge, y)
                x += gap + if (across == cells.size) cell.width else half
            }
            y += row.maxOf { it.height } + under
        }
    }
}

/** Their goal, how often they read, and what they read most, with the way to the rest. Nothing when none of it is known. */
@Composable
internal fun TheirReadingCard(firstName: String, reading: TheirReading?, numbers: NumbersTeaser?, open: () -> Unit) = TitledCard("Reading") {
    reading?.goal?.let { TheirGoalLine(it, reading.year) }
    reading?.summary?.let {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Fact(it.streak, "day streak", Modifier.weight(1f))
            Fact(it.daysThisWeek, if (it.daysThisWeek == 1) "day this week" else "days this week", Modifier.weight(1f))
        }
    }
    if (numbers != null) {
        val words = NumbersWords(firstName)
        Column {
            if (reading?.goal != null || reading?.summary != null) RowDivider(Modifier.padding(bottom = 14.dp))
            NumbersTeaserRows(numbers, words)
            CardAction(words.title, onClick = open)
        }
    }
}

@Composable
private fun TheirGoalLine(goal: TheirGoal, year: Int) {
    val words = "${goal.count} toward their $year goal"
    val ring = @Composable { Box(Modifier.clearAndSetSemantics {}) { GoalRing(goal.percent / 100f, goal.ring, 52.dp) } }
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            ring()
            Text(words, style = Theme.callout)
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            ring()
            Text(words, Modifier.weight(1f), style = Theme.callout)
        }
    }
}

@Composable
private fun Fact(value: Int, label: String, modifier: Modifier) = Column(modifier.number("${Words.formatCount(value)} $label", null), Arrangement.spacedBy(2.dp)) {
    Number(Words.formatCount(value), 22)
    Text(label, color = Theme.colors.inkMuted, style = Theme.footnote)
}
