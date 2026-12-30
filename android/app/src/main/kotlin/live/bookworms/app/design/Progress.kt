package live.bookworms.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import live.bookworms.app.R
import live.bookworms.rules.Percent
import live.bookworms.rules.Words

/** How far you are, as a line that fills. It's never shorter than [least]. */
@Composable
fun ProgressLine(percent: Double, modifier: Modifier = Modifier, height: Dp = 4.dp, least: Dp = 0.dp, fill: Brush = Brush.horizontalGradient(Theme.colors.aurora), track: Color = Theme.colors.surfaceSunken) {
    Box(modifier.fillMaxWidth().height(height).clip(CircleShape).background(track)) {
        Box(Modifier.widthIn(min = least).fillMaxWidth(Percent.whole(percent) / 100f).height(height).background(fill, CircleShape))
    }
}

/** A rating, 1 to 10 halves, on five stars. */
@Composable
fun Stars(rating: Int, modifier: Modifier = Modifier, size: Dp = 16.dp, on: Color = Theme.colors.accent, off: Color = on) {
    // Each drawing has a little room around it, so the row starts where what's over it does.
    Row(modifier.offset(x = -size / 8)) {
        for (star in 1..5) Icon(painterResource(starDrawing(rating, star)), null, Modifier.weight(1f, fill = false).size(size), tint = if (rating >= star * 2 - 1) on else off)
    }
}

/**
 * Five stars to rate with: the left half of a star is half a star, and a tap on what you gave takes
 * it back (null). [name] is what TalkBack calls it; its up and down, and a keyboard's left and
 * right, go half a star at a time.
 */
@Composable
fun StarPicker(rating: Int?, name: String, modifier: Modifier = Modifier, rate: (Int?) -> Unit) {
    val now by rememberUpdatedState(rating ?: 0)
    val give by rememberUpdatedState(rate)
    val set = { halves: Int -> halves.coerceIn(0, 10).let { if (it != now) give(it.takeIf { it > 0 }) } }
    val mirrored = LocalLayoutDirection.current == LayoutDirection.Rtl
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    Row(
        modifier.clip(RoundedCornerShape(12.dp)).then(if (focused) Modifier.border(3.dp, Theme.colors.focus, RoundedCornerShape(12.dp)) else Modifier)
            .pointerInput(mirrored) {
                detectTapGestures { at ->
                    val along = if (mirrored) size.width - at.x else at.x
                    val halves = (along / size.width * 10).toInt().coerceIn(0, 9) + 1
                    set(if (halves == now) 0 else halves)
                }
            }
            .onKeyEvent { key ->
                val step = when (key.key) {
                    Key.DirectionRight, Key.Plus -> 1
                    Key.DirectionLeft, Key.Minus -> -1
                    else -> return@onKeyEvent false
                }
                if (key.type == KeyEventType.KeyDown) set(now + step)
                true
            }
            .focusable(interactionSource = touches)
            .clearAndSetSemantics {
                contentDescription = name
                stateDescription = rating?.let(Words::formatStars) ?: "Not rated"
                progressBarRangeInfo = ProgressBarRangeInfo((rating ?: 0).toFloat(), 0f..10f, steps = 9)
                setProgress { to ->
                    set(to.roundToInt())
                    true
                }
            },
    ) {
        for (star in 1..5) {
            val given = rating ?: 0
            Box(Modifier.size(40.dp, 48.dp), contentAlignment = Alignment.Center) {
                Icon(painterResource(starDrawing(given, star)), null, Modifier.size(32.dp), tint = if (given >= star * 2 - 1) Theme.colors.accent else Theme.colors.inkFaint)
            }
        }
    }
}

/** The [star]th of five for a [rating] in halves. */
internal fun starDrawing(rating: Int, star: Int): Int = when {
    rating >= star * 2 -> R.drawable.star_filled
    rating == star * 2 - 1 -> R.drawable.star_half
    else -> R.drawable.star
}
