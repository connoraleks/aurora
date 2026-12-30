package live.bookworms.app.stats

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.emptyPlace
import live.bookworms.app.library.Outcome
import live.bookworms.rules.FixDay
import live.bookworms.rules.FixState
import live.bookworms.rules.StreakFix

/** "Missed a day?" (StreakFixPanel on the iPhone): the past week, where a missed day can be marked as read and a fixed one taken back. */
@Composable
internal fun StreakFixCard(model: StreakFixModel, hasActivity: Boolean) {
    val state by model.now.collectAsStateWithLifecycle()
    val week = state.week?.takeIf { StreakFix.shows(it, hasActivity) } ?: return
    val scope = rememberCoroutineScope()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val turn: (FixDay) -> Unit = { day ->
        problem = null
        scope.launch { problem = (model.turn(day) as? Outcome.Failed)?.words }
    }
    TitledCard("Missed a day?") {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            val columns = if (Theme.largeText) 2 else 4
            for (line in week.days.chunked(columns)) {
                Row(Modifier.height(IntrinsicSize.Max), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (day in line) Chip(day, state.working == day.date, state.working == null && (day.state == FixState.Fixed || week.left > 0), Modifier.weight(1f).fillMaxHeight()) { turn(day) }
                    repeat(columns - line.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
        Text(StreakFix.note(week.left), color = Theme.colors.inkMuted, style = Theme.callout)
        problem?.let { Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.danger, style = Theme.callout) }
    }
}

private val ChipShape = RoundedCornerShape(12.dp)

@Composable
private fun Chip(day: FixDay, working: Boolean, enabled: Boolean, modifier: Modifier, turn: () -> Unit) {
    val colors = Theme.colors
    val edge = when (day.state) {
        FixState.Read -> Modifier.background(colors.surfaceSunken, ChipShape).border(1.dp, colors.line, ChipShape)
        FixState.Fixed -> Modifier.background(colors.accent.copy(alpha = 0.14f), ChipShape).border(1.dp, colors.accent, ChipShape)
        FixState.Missed -> Modifier.emptyPlace(12.dp, colors.fieldEdge)
    }
    val tap = if (day.state == FixState.Read) Modifier else Modifier.clip(ChipShape).clickable(enabled, role = Role.Button, onClick = turn)
    Column(
        modifier.heightIn(min = 56.dp).then(tap).clearAndSetSemantics { contentDescription = StreakFix.says(day) }.alpha(if (working) 0.5f else 1f).then(edge).padding(horizontal = 4.dp, vertical = 6.dp),
        Arrangement.spacedBy(2.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        Text(StreakFix.short(day.date), color = if (day.state == FixState.Read) colors.inkMuted else colors.ink, textAlign = TextAlign.Center, style = Theme.callout)
        val (words, color) = when (day.state) {
            FixState.Read -> "Read" to colors.success
            FixState.Fixed -> "Fixed · Undo" to colors.accent
            FixState.Missed -> "Mark read" to colors.inkMuted
        }
        Text(words, color = color, textAlign = TextAlign.Center, style = Theme.footnote.copy(fontSize = 12.sp, lineHeight = 16.sp, fontWeight = FontWeight.SemiBold))
    }
}
