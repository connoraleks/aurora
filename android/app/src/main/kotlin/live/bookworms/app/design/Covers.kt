package live.bookworms.app.design

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.R

/** Covers side by side, as many as fit at [minimum] wide, each row as high as what's highest in it. */
@Composable
fun <T> CoverGrid(all: List<T>, minimum: Dp, name: (T) -> Any, modifier: Modifier = Modifier, gap: Dp = 18.dp, item: @Composable (T) -> Unit) =
    EvenGrid(all, { ((it + gap) / (minimum + gap)).toInt().coerceAtLeast(1) }, name, modifier, gap, item = item)

/** The same with as many in a row as [across] says for the width there is, none wider than [most], and [under] between the rows. [equal]: each fills the height of its row. */
@Composable
fun <T> EvenGrid(all: List<T>, across: (Dp) -> Int, name: (T) -> Any, modifier: Modifier = Modifier, gap: Dp = 12.dp, under: Dp = 20.dp, most: Dp = Dp.Infinity, equal: Boolean = false, item: @Composable (T) -> Unit) = BoxWithConstraints(modifier.fillMaxWidth()) {
    val columns = across(maxWidth)
    Column(Modifier.widthIn(max = most * columns + gap * (columns - 1)), verticalArrangement = Arrangement.spacedBy(under)) {
        for (row in all.chunked(columns)) {
            Row(if (equal) Modifier.height(IntrinsicSize.Max) else Modifier, horizontalArrangement = Arrangement.spacedBy(gap)) {
                for (one in row) key(name(one)) { Box(if (equal) Modifier.weight(1f).fillMaxHeight() else Modifier.weight(1f), propagateMinConstraints = equal) { item(one) } }
                repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** How wide a cover with its title under it is, growing with the text as long as a phone still has room for two. */
@Composable
fun coverWidth(): Dp = (84.dp * LocalDensity.current.fontScale).coerceAtMost(150.dp)

/** A row to scroll sideways reaches over its card's padding to the card's edges. The row pads its content by as much. */
fun Modifier.bleeds(edge: Dp) = layout { part, room ->
    val over = edge.roundToPx()
    val placed = part.measure(room.copy(minWidth = room.minWidth + 2 * over, maxWidth = room.maxWidth + 2 * over))
    layout(placed.width - 2 * over, placed.height) { placed.place(-over, 0) }
}

/** The small round mark on a cover's corner. */
@Composable
fun CoverMark(@DrawableRes icon: Int, modifier: Modifier = Modifier) =
    Box(modifier.size(24.dp).background(Theme.colors.accent, CircleShape), contentAlignment = Alignment.Center) {
        Icon(painterResource(icon), null, Modifier.size(16.dp), tint = Theme.colors.accentInk)
    }

/** Whether what it stands on is picked, while several are being picked. Of several books it's some of them, too. */
@Composable
fun PickMark(picked: ToggleableState, modifier: Modifier = Modifier) = Box(
    modifier.size(24.dp).then(if (picked != ToggleableState.Off) Modifier.background(Theme.colors.primary, CircleShape) else Modifier.background(Color.Black.copy(alpha = 0.45f), CircleShape).border(1.5.dp, Color.White, CircleShape)),
    contentAlignment = Alignment.Center,
) { if (picked != ToggleableState.Off) Icon(painterResource(if (picked == ToggleableState.On) R.drawable.check else R.drawable.minus), null, Modifier.size(16.dp), tint = Theme.colors.primaryInk) }

/** Whether a line of a list is picked, in front of it. */
@Composable
fun TickMark(on: Boolean) = if (on) PickMark(ToggleableState.On) else Box(Modifier.size(24.dp).border(1.5.dp, Theme.colors.fieldEdge, CircleShape))

/** A plus on a cover's corner that adds the book. */
@Composable
fun CoverPlus(says: String, busy: Boolean, enabled: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) = CoverRound(R.drawable.plus, says, onClick, modifier, busy, enabled, filled = true)

/** A small round button on a cover's corner. It takes a finger all around it. A [filled] one is what most will want. */
@Composable
fun CoverRound(@DrawableRes icon: Int, says: String, onClick: () -> Unit, modifier: Modifier = Modifier, busy: Boolean = false, enabled: Boolean = true, filled: Boolean = false) = Box(
    modifier.size(48.dp).clip(CircleShape).clickable(enabled = enabled && !busy, role = Role.Button, onClick = onClick).semantics { contentDescription = says },
    contentAlignment = Alignment.Center,
) {
    OnCard {
        val ink = if (filled) Theme.colors.primaryInk else Theme.colors.ink
        Box(Modifier.size(32.dp).then(if (filled) Modifier.background(Theme.colors.primary, CircleShape) else Modifier.background(Theme.card.surfaceRaised, CircleShape).border(1.dp, Theme.card.lineStrong, CircleShape)), contentAlignment = Alignment.Center) {
            if (busy) CircularProgressIndicator(Modifier.size(18.dp), color = ink, strokeWidth = 2.dp)
            else Icon(painterResource(icon), null, Modifier.size(20.dp), tint = ink)
        }
    }
}

/** On a cover that a tap changes. */
@Composable
fun CoverPencil(modifier: Modifier = Modifier) = OnCard {
    Box(modifier.size(28.dp).background(Theme.card.surfaceRaised, CircleShape).border(1.dp, Theme.card.lineStrong, CircleShape), contentAlignment = Alignment.Center) {
        Icon(painterResource(R.drawable.edit), null, Modifier.size(16.dp), tint = Theme.colors.ink)
    }
}

/** A cover to tap, and what belongs to it. TalkBack [says] it all at once. [hold]ing it does something else, which a button of its own does too. While several are being picked it's [picked] or not. TalkBack says what a [tap] does where that isn't plain. */
@Composable
fun CoverTap(says: String, open: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, hold: Hold? = null, picked: ToggleableState? = null, tap: String? = null, content: @Composable () -> Unit) {
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    val focused by touches.collectIsFocusedAsState()
    Column(
        modifier.alpha(if (pressed) 0.7f else 1f).then(if (focused) Modifier.border(3.dp, Theme.colors.focus, CoverShape) else Modifier)
            .combinedClickable(touches, null, enabled, onLongClick = hold?.act, onClick = open)
            .clearAndSetSemantics {
                contentDescription = says
                role = if (picked == null) Role.Button else Role.Checkbox
                if (picked != null) toggleableState = picked
                if (enabled) onClick(tap) { open(); true } else disabled()
                if (enabled && hold != null) onLongClick(hold.says) { hold.act(); true }
            },
    ) { content() }
}

/** The dashed edge of a place where a cover could stand. */
@Composable
fun Modifier.emptyPlace(corner: Dp = 6.dp, line: Color = Theme.colors.lineStrong, fill: Color = Color.Transparent): Modifier {
    return drawBehind {
        drawRoundRect(fill, cornerRadius = CornerRadius(corner.toPx()))
        val wide = 1.5.dp.toPx()
        drawRoundRect(line, Offset(wide / 2, wide / 2), Size(size.width - wide, size.height - wide), CornerRadius(corner.toPx()), Stroke(wide, pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))
    }
}
