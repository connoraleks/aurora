package live.bookworms.app.stats

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.Beside
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.reaching
import live.bookworms.app.library.label
import live.bookworms.rules.Mode

/** Today, this week and your streak as rings (DailyRingsPanel on the iPhone), with what each stands at, and the way to what they aim for. */
@Composable
internal fun RingsCard(rings: List<ReadingStats.Ring>, goals: () -> Unit) = TitledCard("Daily rings", end = { CardAction("Goals", Modifier.reaching(), goals) }) {
    val large = Theme.largeText
    val colors = rings.map { ringColor(it.key) }
    val legend = @Composable { room: Modifier ->
        Column(room, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            rings.forEachIndexed { i, ring ->
                Beside(Modifier.semantics(mergeDescendants = true) {}, gap = 8.dp, under = 2.dp) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(9.dp).background(colors[i], CircleShape))
                        Text(ring.label, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    }
                    Text(ring.caption + if (ring.closed) " ✓" else "", Modifier.semantics { if (ring.closed) contentDescription = "${ring.caption}, done" }, color = Theme.colors.inkMuted, style = Theme.callout)
                }
            }
        }
    }
    if (large) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Rings(rings, colors)
            legend(Modifier)
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(18.dp), verticalAlignment = Alignment.CenterVertically) {
            Rings(rings, colors)
            legend(Modifier.weight(1f))
        }
    }
}

/** The [rings] small, beside what today comes to: "22 of 30 pages today". TalkBack hears all three. */
@Composable
internal fun RingsToday(rings: List<ReadingStats.Ring>) {
    val today = rings.find { it.key == "today" } ?: return
    val says = rings.joinToString(". ") { "${it.label}: ${it.caption}${if (it.closed) ", done" else ""}" }
    Row(Modifier.clearAndSetSemantics { contentDescription = says }, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Rings(rings, rings.map { ringColor(it.key) }, 24.dp)
        OnCard {
            Text(
                "${today.caption} today", Modifier.background(Theme.card.surface, CircleShape).border(1.dp, Theme.card.line, CircleShape).padding(horizontal = 12.dp, vertical = 6.dp),
                color = Theme.colors.ink, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold),
            )
        }
    }
}

/** Each in the next, the first outside. What they stand at is said beside them. */
@Composable
private fun Rings(rings: List<ReadingStats.Ring>, colors: List<Color>, size: Dp = 104.dp) = Canvas(Modifier.size(size)) {
    val width = (size / 9).toPx()
    rings.forEachIndexed { i, ring ->
        val inset = i * width * 1.25f + width / 2
        val across = this.size.width - 2 * inset
        if (across <= width) return@forEachIndexed
        val draw = { color: Color, share: Float, cap: StrokeCap -> drawArc(color, -90f, 360 * share, false, Offset(inset, inset), Size(across, across), style = Stroke(width, cap = cap)) }
        draw(colors[i].copy(alpha = 0.18f), 1f, StrokeCap.Butt)
        if (ring.fraction > 0) draw(colors[i], ring.fraction.toFloat().coerceAtMost(1f), StrokeCap.Round)
    }
}

/** The streak's is a color of its own beside the other two (--ring-streak in globals.css). */
@Composable
private fun ringColor(key: String): Color = when (key) {
    "today" -> Theme.colors.accent
    "week" -> Theme.colors.success
    else -> if (Theme.colors.mode == Mode.Night) Color(0xFFF28B7D) else Color(0xFFA86D1C)
}
