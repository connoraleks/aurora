package live.bookworms.reader.page

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.text.Spanned
import android.text.TextPaint
import android.text.style.LineHeightSpan
import android.text.style.MetricAffectingSpan
import android.text.style.ReplacementSpan
import kotlin.math.roundToInt

/** What a page is drawn with. Looked up while drawing, so other colors need no new layout. */
internal class Ink(var theme: PageTheme = PageTheme.PAPER)

/** Words of one look. Sizes are in pixels. */
internal class Letters(
    val face: Face, val size: Float, private val letterSpacing: Float = 0f, private val smallCaps: Boolean = false,
    /** How far they are raised. */
    private val raised: Float = 0f,
    private val underline: Boolean = false, private val strikethrough: Boolean = false, private val ink: Ink? = null, private val color: (PageTheme) -> Int = { 0 },
) : MetricAffectingSpan() {
    /** How far they reach up and down from where the line stands. Raised ones are figures as a rule, and need no more than those fill. */
    val up = if (raised == 0f) size * face.up else size * 0.75f + raised
    val down = if (raised == 0f) size * face.down else maxOf(0f, size * 0.05f - raised)

    override fun updateMeasureState(paint: TextPaint) {
        paint.typeface = face.typeface
        paint.textSize = size
        if (letterSpacing != 0f) paint.letterSpacing = letterSpacing / size
        if (smallCaps) paint.fontFeatureSettings = "'smcp'"
        paint.baselineShift -= raised.roundToInt()
    }

    override fun updateDrawState(paint: TextPaint) {
        updateMeasureState(paint)
        paint.color = color(ink?.theme ?: return)
        paint.isUnderlineText = underline
        paint.isStrikeThruText = strikethrough
    }
}

internal class PictureSpan(private val href: String, private val width: Int, val height: Int, private val pictures: Pictures) : ReplacementSpan() {
    override fun getSize(paint: Paint, text: CharSequence?, start: Int, end: Int, metrics: Paint.FontMetricsInt?): Int {
        metrics?.apply { ascent = -height; top = -height; descent = 0; bottom = 0 }
        return width
    }

    override fun draw(canvas: Canvas, text: CharSequence?, start: Int, end: Int, x: Float, top: Int, y: Int, bottom: Int, paint: Paint) {
        val picture = pictures.bitmap(href, width, height) ?: return
        canvas.drawBitmap(picture, null, RectF(x, (y - height).toFloat(), x + width, y.toFloat()), Paint(Paint.FILTER_BITMAP_FLAG))
    }
}

/** On a link. A [note] is the id of the footnote it asks for. */
internal class LinkSpan(val target: String, val note: String?)

/**
 * How high each line is: its letters' natural height times [multiple], the extra above them, as the
 * iPhone has it. Left to the phone, lines would differ with each maker's typefaces.
 */
internal class Lines(private val multiple: Float, private val plain: Letters?) : LineHeightSpan {
    override fun chooseHeight(text: CharSequence, start: Int, end: Int, spanStart: Int, lineHeight: Int, metrics: Paint.FontMetricsInt) {
        val letters = (text as Spanned).getSpans(start, end, Letters::class.java).toList().ifEmpty { listOfNotNull(plain) }
        val picture = text.getSpans(start, end, PictureSpan::class.java).maxOfOrNull { it.height } ?: 0
        var up = letters.maxOfOrNull { it.up } ?: 0f
        var down = letters.maxOfOrNull { it.down } ?: 0f
        if (letters.isNotEmpty() && (start until end).any { text[it].isTall() }) {
            val size = letters.maxOf { it.size }
            up = maxOf(up, size * 1.15f)
            down = maxOf(down, size * 0.45f)
        }
        metrics.descent = down.roundToInt()
        metrics.ascent = metrics.descent - maxOf((up + down) * multiple, picture + down).roundToInt()
        metrics.top = metrics.ascent
        metrics.bottom = metrics.descent
    }

    /** Hebrew, Arabic, the scripts of India, Thai and their neighbors pile signs above and below their letters. */
    private fun Char.isTall() = this in '\u0590'..'\u109F' || this in '\u1780'..'\u1AFF'
}
