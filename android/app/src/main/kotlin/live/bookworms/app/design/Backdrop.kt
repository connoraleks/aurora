package live.bookworms.app.design

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.unit.dp
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.min

/** The page behind a whole screen, corner to corner: the app's color, lit by a soft glow. */
@Composable
fun Modifier.page(): Modifier {
    val colors = Theme.colors
    val look = Theme.look
    // Cover glow is the only one of the three with the app's own colors in it.
    val strength = if (look.backdropStyle == "cover") min(1f, 0.45f * look.backdropIntensity / 100f) else 0f
    return fillMaxSize().drawBehind {
        drawRect(colors.bg)
        if (strength > 0) glow(colors.glow, strength)
    }
}

/** Three wide soft circles: one at the top start, one at the end's edge, one at the foot. */
private fun DrawScope.glow(colors: List<Color>, strength: Float) = drawIntoCanvas { canvas ->
    val w = size.width
    val h = size.height
    canvas.saveLayer(Rect(Offset.Zero, size), Paint().apply { alpha = strength })
    softCircle(colors[0], Offset(w * 0.05f, 0f), w * 0.55f)
    softCircle(colors[1], Offset(w * 1.05f, h / 2 - w * 0.05f), w * 0.5f)
    softCircle(colors[2], Offset(w * 0.3f, h), w * 0.45f)
    canvas.restore()
}

/**
 * A circle as if blurred, drawn as a gradient: it looks the same on phones too old to blur, and
 * costs nothing while a list scrolls over it.
 */
private fun DrawScope.softCircle(color: Color, center: Offset, radius: Float) {
    val blur = 90.dp.toPx()
    val reach = radius + blur * 2.5f
    val stops = Array(STEPS + 1) { i ->
        val at = i / STEPS.toFloat()
        at to color.copy(alpha = shareLeft((at * reach - radius) / blur))
    }
    drawRect(Brush.radialGradient(*stops, center = center, radius = reach), topLeft = center - Offset(reach, reach), size = Size(reach * 2, reach * 2))
}

private const val STEPS = 32

/** How much of an edge is left [x] blurs outside it: one half on it, all inside, none outside. */
private fun shareLeft(x: Float): Float {
    // The normal distribution's tail (Zelen and Severo, 26.2.17).
    val t = 1 / (1 + 0.2316419 * abs(x))
    val tail = 0.3989423 * exp(-x * x / 2.0) * t * (0.3193815 + t * (-0.3565638 + t * (1.781478 + t * (-1.821256 + t * 1.330274))))
    return (if (x >= 0) tail else 1 - tail).toFloat().coerceIn(0f, 1f)
}
