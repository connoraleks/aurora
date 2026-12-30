package live.bookworms.app.design

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.util.LruCache
import androidx.compose.foundation.layout.Spacer
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.ceil
import kotlin.math.min
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeArt

private val paths = ConcurrentHashMap<Keepsake, List<Pair<KeepsakeArt.Layer, Path>>>()
private fun Keepsake.paths() = paths.getOrPut(this) { art.map { it to PathParser().parsePathString(it.path).toPath() } }

/** A keepsake as wide and tall as there's room for, standing on its foot in the middle. What's under it, or [shadow], is drawn by whoever stands it there. */
@Composable
fun KeepsakeFace(keepsake: Keepsake, modifier: Modifier = Modifier, shadow: Boolean = false) = Spacer(
    modifier.drawBehind {
        val wide = min(size.width, size.height * (KeepsakeArt.WIDE / KeepsakeArt.TALL).toFloat())
        if (shadow) contactShadow(Offset(size.width / 2, size.height), wide)
        keepsake(keepsake, Offset(size.width / 2, size.height), wide)
    },
)

/** Draws one [wide] pixels wide, whose foot stands at [foot]. */
fun DrawScope.keepsake(keepsake: Keepsake, foot: Offset, wide: Float) {
    val by = wide / KeepsakeArt.WIDE.toFloat()
    translate(foot.x - wide / 2, foot.y - KeepsakeArt.TALL.toFloat() * by) {
        scale(by, Offset.Zero) {
            for ((layer, path) in keepsake.paths()) {
                layer.fill?.let { drawPath(path, color(it), (layer.opacity ?: 1.0).toFloat()) }
                layer.stroke?.let { drawPath(path, color(it), style = Stroke((layer.width ?: 1.0).toFloat(), cap = StrokeCap.Round, join = StrokeJoin.Round)) }
            }
        }
    }
}

/** What it casts on the page where there's no board. */
private fun DrawScope.contactShadow(foot: Offset, wide: Float) {
    val across = wide * 0.8f + 10.dp.toPx()
    val tall = 18.dp.toPx()
    val middle = Offset(foot.x, foot.y + 3.dp.toPx())
    scale(1f, tall / across, middle) {
        drawCircle(Brush.radialGradient(0f to Color.Black.copy(alpha = 0.4f), 0.5f to Color.Black.copy(alpha = 0.26f), 1f to Color.Transparent, center = middle, radius = across / 2), across / 2, middle)
    }
}

/** The soft shade around a keepsake: it follows the drawing's own outline. */
object KeepsakeShade {
    private const val CELL = 2f
    private const val ROOM = 26f
    private val made = LruCache<Pair<Keepsake, Dp>, Soft>(24)

    /** For one drawn this [wide]. */
    fun of(keepsake: Keepsake, wide: Dp): Soft = made.get(keepsake to wide) ?: soft(keepsake, wide.value).also { made.put(keepsake to wide, it) }

    private fun soft(keepsake: Keepsake, wide: Float): Soft {
        val tall = wide * (KeepsakeArt.TALL / KeepsakeArt.WIDE).toFloat()
        val outline = Bitmap.createBitmap(ceil((wide + 2 * ROOM) / CELL).toInt(), ceil((tall + 2 * ROOM) / CELL).toInt(), Bitmap.Config.ARGB_8888)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = android.graphics.Color.BLACK
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        Canvas(outline).run {
            scale(outline.width / (wide + 2 * ROOM), outline.height / (tall + 2 * ROOM))
            translate(ROOM, ROOM)
            scale(wide / KeepsakeArt.WIDE.toFloat(), wide / KeepsakeArt.WIDE.toFloat())
            for ((layer, path) in keepsake.paths()) {
                paint.style = if (layer.stroke == null) Paint.Style.FILL else Paint.Style.STROKE
                paint.strokeWidth = (layer.width ?: 1.0).toFloat()
                drawPath(path.asAndroidPath(), paint)
            }
        }
        // Twice, as thin parts cast little: close around it, and then around that.
        val close = soften(outline, 4 / CELL)
        val both = soften(outline.with(close), 7 / CELL).with(close)
        return Soft(both.asImageBitmap(), ROOM.dp)
    }

    private fun Bitmap.with(other: Bitmap): Bitmap = copy(Bitmap.Config.ARGB_8888, true).also { Canvas(it).drawBitmap(other, 0f, 0f, null) }
}
