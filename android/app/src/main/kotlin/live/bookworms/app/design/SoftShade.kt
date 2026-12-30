package live.bookworms.app.design

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.graphics.Shader
import android.util.LruCache
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.math.ceil
import kotlin.math.roundToInt
import kotlinx.serialization.json.put
import live.bookworms.rules.Mode

/** A blurred picture for behind books, drawn small, and how much [room] around them its blur takes. */
class Soft(val picture: ImageBitmap, val room: Dp)

/** The soft shade around what stands on a shelf (ShelfShade on the iPhone): its outline, a little larger, blurred. */
object ShelfShade {
    val Spread = 8.dp
    private const val BLUR = 14f
    private const val CELL = 4f
    private const val ROOM = 40f
    private val made = LruCache<DpSize, Soft>(12)
    private val rows = LruCache<Pair<List<DpRect>, DpSize>, Soft>(24)

    /** For a cover, or a stack's outline, of this size. */
    fun of(size: DpSize): Soft = made.get(size) ?: soft(listOf(DpRect(0.dp, 0.dp, size.width + Spread * 2, size.height + Spread * 2)), DpSize(size.width + Spread * 2, size.height + Spread * 2), corner = 4 + Spread.value).also { made.put(size, it) }

    /** For spines, which stand shoulder to shoulder: one outline for them all. The row above asks for it too, and so does a page that's drawn again. */
    fun of(spines: List<DpRect>, size: DpSize): Soft = (spines to size).let { row -> rows.get(row) ?: soft(spines, size, 0f).also { rows.put(row, it) } }

    private fun soft(parts: List<DpRect>, size: DpSize, corner: Float): Soft {
        val w = ceil((size.width.value + 2 * ROOM) / CELL).toInt()
        val h = ceil((size.height.value + 2 * ROOM) / CELL).toInt()
        val whole = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        // The picture is stretched to the size it's for, so that is what it's drawn to.
        val across = w / (size.width.value + 2 * ROOM)
        val down = h / (size.height.value + 2 * ROOM)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.BLACK }
        Canvas(whole).run { for (it in parts) drawRoundRect(RectF((it.left.value + ROOM) * across, (it.top.value + ROOM) * down, (it.right.value + ROOM) * across, (it.bottom.value + ROOM) * down), corner * across, corner * down, paint) }
        return Soft(soften(whole, BLUR / CELL).asImageBitmap(), ROOM.dp)
    }
}

/** A book being read glows in its cover's colors: the cover again behind it, blurred, fading toward its foot so that it never ends in a line at the board (BookGlows on the iPhone). */
object BookGlow {
    val Spread = 5.dp
    private const val CELL = 3f
    private const val BLUR = 12f
    private const val ROOM = 36f

    /** Wide enough for any cover: it's stretched to the one it's behind. */
    private const val WIDE = 114f

    fun of(cover: Bitmap): Soft {
        val w = ((WIDE + 2 * ROOM) / CELL).roundToInt()
        val h = ((WIDE * 1.5f + 2 * ROOM) / CELL).roundToInt()
        val art = RectF(ROOM / CELL, ROOM / CELL, w - ROOM / CELL, h - ROOM / CELL)
        val glow = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val fade = Paint().apply {
            shader = LinearGradient(0f, art.top + art.height() * 0.45f, 0f, art.top + art.height() * 0.92f, android.graphics.Color.BLACK, android.graphics.Color.TRANSPARENT, Shader.TileMode.CLAMP)
            xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
        }
        Canvas(glow).run {
            drawRoundRect(art, 28 / CELL, 28 / CELL, filling(cover, art.width(), art.height(), art.left, art.top, wideFrom = 1f).apply { colorFilter = saturated(1.25f) })
            drawRect(0f, 0f, w.toFloat(), h.toFloat(), fade)
        }
        return Soft(soften(glow, BLUR / CELL).asImageBitmap(), ROOM.dp)
    }
}

/** Draws it behind [around], in its own colors or all in one. */
fun DrawScope.soft(soft: Soft, around: Rect, alpha: Float = 1f, color: Color? = null) {
    val at = around.inflate(soft.room.toPx())
    drawImage(soft.picture, dstOffset = at.topLeft.whole(), dstSize = IntSize(at.width.roundToInt(), at.height.roundToInt()), alpha = alpha, colorFilter = color?.let { ColorFilter.tint(it) })
}

private fun Offset.whole() = IntOffset(x.roundToInt(), y.roundToInt())
