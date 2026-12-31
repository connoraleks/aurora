package live.bookworms.app.design

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Shader
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * A blurred copy, the same size; [blur] is in its own pixels. For small pictures that are drawn
 * large: Android can blur by itself only from version 12, and then does it again with every frame.
 */
fun soften(picture: Bitmap, blur: Float): Bitmap {
    val w = picture.width
    val h = picture.height
    val pixels = IntArray(w * h).also { picture.getPixels(it, 0, w, 0, 0, w, h) }
    val reach = ceil(blur * 3).toInt()
    val weights = FloatArray(reach * 2 + 1) { exp(-(it - reach) * (it - reach) / (2 * blur * blur)) }
    val sum = weights.sum()
    for (i in weights.indices) weights[i] /= sum

    // Alpha, then each color times its alpha, so what's clear outside doesn't darken the edges.
    val parts = Array(4) { part ->
        FloatArray(w * h) { i ->
            val c = pixels[i]
            val a = Color.alpha(c).toFloat()
            when (part) { 0 -> a; 1 -> Color.red(c) * a; 2 -> Color.green(c) * a; else -> Color.blue(c) * a }
        }
    }
    for (part in parts) {
        spread(part, w, h, 1, w, weights, reach)
        spread(part, h, w, w, 1, weights, reach)
    }
    for (i in pixels.indices) {
        val a = parts[0][i]
        pixels[i] = if (a < 0.5f) 0 else Color.argb(a.roundToInt(), (parts[1][i] / a).roundToInt(), (parts[2][i] / a).roundToInt(), (parts[3][i] / a).roundToInt())
    }
    return Bitmap.createBitmap(pixels, w, h, Bitmap.Config.ARGB_8888)
}

/** One pass: each of [lines] lines of [length], whose pixels are [step] apart. */
private fun spread(part: FloatArray, length: Int, lines: Int, step: Int, line: Int, weights: FloatArray, reach: Int) {
    val row = FloatArray(length)
    for (n in 0 until lines) {
        val start = n * line
        for (i in 0 until length) row[i] = part[start + i * step]
        for (i in 0 until length) {
            var sum = 0f
            for (j in max(0, i - reach)..minOf(length - 1, i + reach)) sum += row[j] * weights[j - i + reach]
            part[start + i * step] = sum
        }
    }
}

/**
 * The covers a page is lit by, blurred to color: [top] is the first one across the top of the
 * screen, fading down, and [shelf] the others as soft circles for its foot. Null and empty while
 * they load. The sizes and strengths are CoverGlow's and ShelfGlow's in Theme.swift.
 */
class GlowArt(val top: Bitmap?, val shelf: List<Bitmap>) {
    companion object {
        val Waiting = GlowArt(null, emptyList())

        /** One pixel of these pictures is this much of the screen. Blurred this far, nobody can tell. */
        const val CELL = 10

        /** How wide a book's circle is, or this share of a wide screen. */
        const val CIRCLE = 448
        const val CIRCLE_SHARE = 0.3f

        /** How much wider the picture of one is, with the room its blur needs. */
        val ROOM: Float get() = (CIRCLE + 6f * CIRCLE_BLUR) / CIRCLE
        private const val CIRCLE_BLUR = 70
        private const val TOP_BLUR = 60

        /** The first one lights the top, unless none of them is [led] by it. */
        fun of(covers: List<Bitmap>, widthDp: Int, heightDp: Int, led: Boolean = true): GlowArt {
            val lead = covers.firstOrNull() ?: return Waiting
            val foot = covers.drop(if (led) 1 else 0).ifEmpty { covers }.take(if (widthDp < 640) 3 else 6)
            return GlowArt(if (!led) null else top(lead, max(1, widthDp / CELL), max(1, (heightDp * 0.6f / CELL).roundToInt())), foot.map(::circle))
        }

        private fun top(cover: Bitmap, w: Int, h: Int): Bitmap {
            val filled = canvas(w, h) { drawRect(0f, 0f, w.toFloat(), h.toFloat(), filling(cover, w.toFloat(), h.toFloat())) }
            val soft = soften(filled, TOP_BLUR / CELL.toFloat())
            val fade = Paint().apply {
                shader = LinearGradient(0f, 0f, 0f, h.toFloat(), intArrayOf(Color.BLACK, Color.argb(153, 0, 0, 0), Color.TRANSPARENT), null, Shader.TileMode.CLAMP)
                xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
            }
            return canvas(w, h) {
                drawBitmap(soft, 0f, 0f, null)
                drawRect(0f, 0f, w.toFloat(), h.toFloat(), fade)
            }
        }

        private fun circle(cover: Bitmap): Bitmap {
            val across = CIRCLE / CELL.toFloat()
            val whole = (across * ROOM).roundToInt()
            val paint = filling(cover, across, across, (whole - across) / 2, (whole - across) / 2).apply { colorFilter = saturated(1.5f) }
            return soften(canvas(whole, whole) { drawCircle(whole / 2f, whole / 2f, across / 2, paint) }, CIRCLE_BLUR / CELL.toFloat())
        }

        private inline fun canvas(w: Int, h: Int, draw: Canvas.() -> Unit): Bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { Canvas(it).draw() }
    }
}

/** [cover] over a [w] by [h] space that starts at [x] and [y], cut where it's too long: of one wider than [wideFrom], the right side stays, its front. */
internal fun filling(cover: Bitmap, w: Float, h: Float, x: Float = 0f, y: Float = 0f, wideFrom: Float = Float.MAX_VALUE): Paint {
    val scale = max(w / cover.width, h / cover.height)
    val place = Matrix().apply {
        setScale(scale, scale)
        postTranslate(x + (w - cover.width * scale) / if (cover.width > cover.height * wideFrom) 1 else 2, y + (h - cover.height * scale) / 2)
    }
    return Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG).apply {
        shader = BitmapShader(cover, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply { setLocalMatrix(place) }
    }
}

internal fun saturated(by: Float) = ColorMatrixColorFilter(ColorMatrix().apply { setSaturation(by) })
