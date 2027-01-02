package live.bookworms.app.design

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.dp
import kotlin.math.abs
import kotlin.math.sign
import kotlinx.coroutines.launch
import live.bookworms.app.R

/**
 * A line that's [done] with when it's swiped to either side: past a third of its width, where a
 * check darkens and the phone ticks, or with a quick flick. Less than that and it comes back.
 * Nothing says so, so there must be a button for the same.
 */
@Composable
internal fun Swiped(enabled: Boolean, done: () -> Unit, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val scope = rememberCoroutineScope()
    val feel = LocalHapticFeedback.current
    val act by rememberUpdatedState(done)
    val at = remember { Animatable(0f) }
    var width by remember { mutableFloatStateOf(1f) }
    var going by remember { mutableStateOf(false) }
    val armed by remember { derivedStateOf { abs(at.value) > width / 3 } }
    val side by remember { derivedStateOf { at.value.sign } }
    Box(
        modifier.onSizeChanged { width = it.width.coerceAtLeast(1).toFloat() }.draggable(
            rememberDraggableState { by ->
                scope.launch {
                    val before = armed
                    at.snapTo(at.value + by)
                    if (armed && !before) feel.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                }
            },
            Orientation.Horizontal, enabled && !going,
            onDragStopped = { speed ->
                // About where a flick would carry it.
                val flicked = abs(at.value + speed / 4) > width * 0.6f && speed.sign == at.value.sign
                if (!armed && !flicked) {
                    at.animateTo(0f)
                } else scope.launch {
                    going = true
                    try {
                        at.animateTo(width * at.value.sign, tween(120))
                    } finally {
                        // Also when the page went away meanwhile.
                        act()
                    }
                    at.snapTo(0f)
                    going = false
                }
            },
        ),
    ) {
        if (side != 0f) TextIcon(R.drawable.check, 20.dp, if (armed) Theme.colors.ink else Theme.colors.inkMuted, Modifier.align(if (side < 0) AbsoluteAlignment.CenterRight else AbsoluteAlignment.CenterLeft).padding(horizontal = 12.dp))
        Box(
            Modifier.graphicsLayer {
                translationX = at.value
                alpha = 1 - (abs(at.value) / width).coerceAtMost(1f) * 0.6f
            },
        ) { content() }
    }
}
