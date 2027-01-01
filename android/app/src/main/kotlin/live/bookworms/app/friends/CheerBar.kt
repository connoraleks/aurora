package live.bookworms.app.friends

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.Cheer
import live.bookworms.rules.CheerCount
import live.bookworms.rules.Words

/** The three cheers under what a friend did: a tap gives one, another takes it back. [more] stands after them, or under them without the room. */
@Composable
internal fun CheerBar(counts: List<CheerCount>, toggle: (Cheer, give: Boolean) -> Unit, more: @Composable () -> Unit = {}) = Pills {
    for (count in counts) EmojiPill(count.cheer.emoji, count.cheer.label, count.count, count.mine, "Cheer") { toggle(count.cheer, !count.mine) }
    more()
}

/** An emoji that's been given [count] times, by you too when it's [mine]. A tap gives it, which TalkBack is told by [give], or takes it back. */
@Composable
internal fun EmojiPill(emoji: String, label: String, count: Int, mine: Boolean, give: String, turn: () -> Unit) {
    val touch = LocalHapticFeedback.current
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    Box(
        Modifier.reaching()
            .clickable(touches, null, onClickLabel = if (mine) "Take it back" else give, role = Role.Button) {
                touch.performHapticFeedback(HapticFeedbackType.ContextClick)
                turn()
            }
            .semantics {
                contentDescription = says(label, count)
                selected = mine
            }
            .defaultMinSize(48.dp, 48.dp),
        contentAlignment = Alignment.Center,
    ) {
        Shape(emoji, count, mine, Modifier.seen().clip(CircleShape).then(if (mine) Modifier.background(Theme.colors.accentSoft) else Modifier).border(if (focused) 3.dp else 1.dp, if (focused) Theme.colors.focus else if (mine) Theme.colors.accent else Theme.colors.line, CircleShape).indication(touches, ripple()))
    }
}

/** What others gave you, where there's nothing to tap. */
@Composable
internal fun CheerCounts(counts: List<CheerCount>) {
    val given = counts.filter { it.count > 0 }
    if (given.isNotEmpty()) Pills { for (count in given) Shape(count.cheer.emoji, count.count, count.mine, Modifier.border(1.dp, Theme.colors.line, CircleShape), Modifier.semantics { contentDescription = says(count.cheer.label, count.count) }) }
}

/** They wrap with room for a finger between the lines. */
@Composable
internal fun Pills(content: @Composable () -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(12.dp), itemVerticalAlignment = Alignment.CenterVertically) { content() }

/** "On fire, 2" */
private fun says(label: String, count: Int) = if (count > 0) "$label, ${Words.formatCount(count)}" else label

@Composable
private fun Shape(emoji: String, count: Int, mine: Boolean, look: Modifier, says: Modifier = Modifier) = Box(says) {
    Row(look.defaultMinSize(48.dp, 32.dp).clearAndSetSemantics {}.padding(horizontal = 10.dp, vertical = 5.dp), horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
        Text(emoji, style = Theme.callout)
        if (count > 0) Text(Words.formatCount(count), color = if (mine) Theme.colors.ink else Theme.colors.inkMuted, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
    }
}
