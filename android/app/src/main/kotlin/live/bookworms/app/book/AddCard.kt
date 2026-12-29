package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Theme

/** Where a book that isn't in your library can go in it. [busy] while it's on its way. */
@Composable
internal fun AddCard(busy: Boolean, add: (status: String) -> Unit, alreadyRead: () -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    var asked by remember { mutableStateOf<String?>(null) }
    val button = @Composable { label: String, status: String, kind: PillKind ->
        PillButton(label, {
            asked = status
            add(status)
        }, kind = kind, enabled = !busy, working = busy && asked == status)
    }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        AddButtons {
            button("Want to read", "want_to_read", PillKind.Primary)
            button("Reading now", "reading", PillKind.Secondary)
            PillButton("Already read", alreadyRead, kind = PillKind.Secondary, enabled = !busy)
        }
        Text(
            "Add it to log your progress, however you're reading it, or to your history if you've already read it.",
            Modifier.fillMaxWidth(), color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.footnote,
        )
    }
}

/** Three in a line when they fit. Else two, over a wide third. Else one under the other. */
@Composable
private fun AddButtons(content: @Composable () -> Unit) = Layout(content, Modifier.fillMaxWidth()) { parts, room ->
    val gap = 10.dp.roundToPx()
    val wants = parts.map { it.maxIntrinsicWidth(Constraints.Infinity) }
    val all = wants.sum() + gap * (parts.size - 1)
    val inOne = all <= room.maxWidth
    val width = if (inOne) all else minOf(room.maxWidth, 400.dp.roundToPx())
    val half = (width - gap) / 2
    val widths = when {
        inOne -> wants
        wants.take(2).max() <= half -> listOf(half, half, width)
        else -> parts.map { width }
    }
    val placed = parts.mapIndexed { i, part -> part.measure(Constraints(minWidth = widths[i], maxWidth = widths[i])) }
    val start = (room.maxWidth - width) / 2
    // Where each stands, and how far down they reach.
    var x = 0
    var y = 0
    var line = 0
    val at = placed.map {
        if (x > 0 && x + it.width > width) {
            x = 0
            y += line + gap
            line = 0
        }
        val spot = start + x to y
        x += it.width + gap
        line = maxOf(line, it.height)
        spot
    }
    layout(room.maxWidth, y + line) { placed.forEachIndexed { i, part -> part.placeRelative(at[i].first, at[i].second) } }
}
