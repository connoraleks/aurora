package live.bookworms.app.friends

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.EvenGrid
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Overline
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.Theme
import live.bookworms.rules.FormatShare
import live.bookworms.rules.PortraitLine
import live.bookworms.rules.ReaderPortrait

/**
 * What the app writes about a reader from what they logged: how they read as a ring, a few numbers, and the lines those don't say (ReaderPortraitView on the iPhone).
 * With [share] it's your own, which says what it takes until there's enough for one.
 */
@Composable
internal fun PortraitCard(portrait: ReaderPortrait, share: (() -> Unit)?) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Box(Modifier.weight(1f).clearAndSetSemantics { contentDescription = "Reader portrait"; heading() }) { Overline("Reader portrait", Theme.colors.accent) }
                if (share != null && portrait.ready) RoundButton(R.drawable.share, "Share as picture", share)
            }
            if (portrait.ready) Text(portrait.headline, style = Theme.display(26).copy(fontWeight = FontWeight.SemiBold)) else Hint(ReaderPortrait.EMPTY)
        }
        if (!portrait.ready) return@Column
        // The numbers stand beside the ring where they fit, else under it.
        if (portrait.formats.isNotEmpty() || portrait.numbers.isNotEmpty()) FlowRow(horizontalArrangement = Arrangement.spacedBy(32.dp), verticalArrangement = Arrangement.spacedBy(16.dp), itemVerticalAlignment = Alignment.CenterVertically) {
            if (portrait.formats.isNotEmpty()) Formats(portrait.formats)
            if (portrait.numbers.isNotEmpty()) NumberCells { for (number in portrait.numbers) NumberCell(number.value, number.label) }
        }
        if (portrait.lines.isNotEmpty()) EvenGrid(portrait.lines, { if (it >= 520.dp) 2 else 1 }, { it.label }, gap = 24.dp, under = 12.dp) { Line(it) }
        Text(if (share != null && portrait.datesHidden) "${ReaderPortrait.CAPTION} ${ReaderPortrait.DATES_HIDDEN}" else ReaderPortrait.CAPTION, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

@Composable
private fun Line(line: PortraitLine) = Column(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "${line.label}: ${line.value}" }, Arrangement.spacedBy(2.dp)) {
    Text(line.label, color = Theme.colors.inkMuted, style = Theme.footnote)
    Text(line.value, style = Theme.callout)
}

/** A ring with a part for each format, and what each part is beside it. */
@Composable
private fun Formats(shares: List<FormatShare>) = Row(
    Modifier.clearAndSetSemantics { contentDescription = "Format: ${shares.joinToString { it.words }}" }, Arrangement.spacedBy(20.dp), Alignment.CenterVertically,
) {
    val accent = Theme.colors.accent
    // The biggest share first: the page's accent, the same at half strength, a quiet gray.
    val colors = listOf(accent, accent.copy(alpha = 0.5f), Theme.colors.inkFaint)
    Ring(shares, colors)
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        shares.forEachIndexed { i, share ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(10.dp).background(colors[i], CircleShape))
                Text(share.words, style = Theme.callout.copy(fontFeatureSettings = "tnum"))
            }
        }
    }
}

private val FormatShare.words get() = "${format.label} $percent%"

@Composable
private fun Ring(shares: List<FormatShare>, colors: List<Color>) = Canvas(Modifier.size(84.dp)) {
    val wide = 12.dp.toPx()
    // A sliver still shows, and one format alone is a whole ring.
    val sizes = shares.map { maxOf(it.percent, 2).toFloat() }
    val gap = if (shares.size > 1) 0.016f else 0f
    var from = 0f
    sizes.forEachIndexed { i, size ->
        val part = size / sizes.sum()
        drawArc(colors[i], from * 360 - 90, maxOf(0.004f, part - gap) * 360, false, Offset(wide / 2, wide / 2), Size(this.size.width - wide, this.size.height - wide), style = Stroke(wide))
        from += part
    }
}
