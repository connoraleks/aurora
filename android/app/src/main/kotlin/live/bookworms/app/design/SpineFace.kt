package live.bookworms.app.design

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import java.util.Locale
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sqrt
import live.bookworms.app.R
import live.bookworms.rules.MarkKind
import live.bookworms.rules.SpineBinding
import live.bookworms.rules.SpineBox
import live.bookworms.rules.SpineLayout
import live.bookworms.rules.SpineMark
import live.bookworms.rules.SpinePaint
import live.bookworms.rules.SpinePalette
import live.bookworms.rules.SpineStyle
import live.bookworms.rules.Spines

/**
 * A book standing spine-out: its cover's colors as they'd look printed, the rules or blocks of its
 * binding, the title down the spine in its genre's lettering, and the author's surname. The rules
 * say where everything goes on a shelf this [tall]. The same drawing as ios/Shared/SpineFace.swift.
 * It's a picture of a book, so its words don't grow with the text.
 */
@Composable
fun SpineFace(layout: SpineLayout, palette: SpinePalette, tall: Dp, modifier: Modifier = Modifier) {
    val paint = remember(palette) { Spines.paint(palette) }
    val measurer = rememberTextMeasurer(cacheSize = 0)
    val density = LocalDensity.current
    val weave = remember(tall, density) { if (layout.binding.smooth) null else weave(with(density) { tall.toPx() } / 110) }
    Spacer(
        modifier.size(tall * layout.width.toFloat(), tall * layout.height.toFloat()).drawWithCache {
            val shelf = tall.toPx()
            val face = Face(layout, paint, shelf)
            val title = Lettering(measurer, this, layout.title.lines, layout.style.face(), layout.title.size * shelf, layout.style.upper, layout.title.box.on(shelf))
            val author = layout.author?.run {
                if (across) Lettering(measurer, this@drawWithCache, listOf(text), layout.style.face(), size * shelf, layout.style.upper, box.on(shelf), across = true)
                else Lettering(measurer, this@drawWithCache, listOf(text), TextStyle(fontWeight = FontWeight.SemiBold), size * shelf, upper = true, box.on(shelf), tracking = Spines.AUTHOR_TRACKING)
            }
            val outline = layout.binding.outline(size, this)
            onDrawBehind {
                // Its shade on the next book.
                val shade = 3.5f * density.density
                drawRect(Brush.horizontalGradient(listOf(Color.Black.copy(alpha = 0.4f), Color.Transparent), size.width - 1, size.width + shade), Offset(size.width - 1, size.height * 0.02f), Size(shade, size.height * 0.98f))
                clipPath(outline) {
                    drawRect(hex(paint.base))
                    if (weave != null) drawRect(weave)
                    for (mark in layout.marks) with(face) { print(mark) }
                    title.draw(this, hex(if (layout.binding == SpineBinding.Label) paint.paperInk else paint.ink))
                    author?.draw(this, hex(if (layout.binding == SpineBinding.Jacket) paint.plateInk else paint.ink))
                    with(face) { light() }
                }
            }
        },
    )
}

private fun hex(color: String): Color = color(color)

/** [mix]ed toward white above 0, and toward black below. */
private fun hex(color: String, mix: Float): Color = lerp(hex(color), if (mix > 0) Color.White else Color.Black, kotlin.math.abs(mix))

private fun SpineBox.on(shelf: Float) = Rect(Offset((x * shelf).toFloat(), (y * shelf).toFloat()), Size((w * shelf).toFloat(), (h * shelf).toFloat()))

/** A paperback is cut square. The others round off at the head. */
private fun SpineBinding.outline(size: Size, density: Density): Path = with(density) {
    val head = CornerRadius((if (this@outline == SpineBinding.Stripe) 1f else 3.2f) * density.density)
    val foot = CornerRadius(density.density)
    Path().apply { addRoundRect(RoundRect(Rect(Offset.Zero, size), head, head, foot, foot)) }
}

private val faces: Map<SpineStyle, TextStyle> = mapOf(
    SpineStyle.Engraved to Font(R.font.cinzel_bold, FontWeight.Bold),
    SpineStyle.Tech to Font(R.font.exo2_bold, FontWeight.Bold),
    SpineStyle.Condensed to Font(R.font.oswald_semibold, FontWeight.SemiBold),
    SpineStyle.Poster to Font(R.font.bebas_neue, FontWeight.Normal),
    SpineStyle.Heavy to Font(R.font.anton, FontWeight.Normal),
    SpineStyle.Bookish to Font(R.font.libre_baskerville_bold, FontWeight.Bold),
    SpineStyle.Rounded to Font(R.font.fredoka_semibold, FontWeight.SemiBold),
    SpineStyle.Plain to Font(R.font.fraunces_semibold, FontWeight.SemiBold),
).mapValues { (_, font) -> TextStyle(fontFamily = FontFamily(font), fontWeight = font.weight) }

private fun SpineStyle.face() = faces.getValue(this)

/** The fine weave of a cloth or leather binding: a thread every [pitch] pixels, both ways. */
private fun weave(pitch: Float): Brush {
    val side = pitch.roundToInt().coerceAtLeast(2)
    val tile = ImageBitmap(side, side)
    Canvas(tile).run {
        drawRect(Rect(0f, 0f, side.toFloat(), 1f), Paint().apply { color = Color.White.copy(alpha = 0.03f) })
        drawRect(Rect(0f, 0f, 1f, side.toFloat()), Paint().apply { color = Color.Black.copy(alpha = 0.04f) })
    }
    return ShaderBrush(ImageShader(tile, TileMode.Repeated, TileMode.Repeated))
}

/** Lines centered in their [box] on a spine: down it, read from the top with the first one on the right, or level [across] it. */
private class Lettering(
    measurer: TextMeasurer, density: Density, lines: List<String>, face: TextStyle, private val high: Double, upper: Boolean, private val box: Rect, private val across: Boolean = false,
    tracking: Double = if (upper) Spines.CAPS_TRACKING else 0.0,
) {
    private val lines: List<TextLayoutResult> = run {
        val room = floor(if (across) box.width else box.height).toInt().coerceAtLeast(1)
        lines.map { line ->
            val words = if (upper) line.uppercase(Locale.ROOT) else line
            fun set(scale: Double, most: Int = Constraints.Infinity) = with(density) {
                val style = face.copy(fontSize = (high * scale).toFloat().toSp(), letterSpacing = (high * scale * tracking).toFloat().toSp())
                measurer.measure(words, style, TextOverflow.Ellipsis, softWrap = false, maxLines = 1, constraints = Constraints(maxWidth = most))
            }
            // It's sized to fit from the faces' own letter widths. This is for letters from another one.
            val whole = set(1.0)
            val scale = room / max(1, whole.size.width).toDouble()
            if (scale >= 1) whole else set(max(scale, 0.7) * 0.995, room)
        }
    }

    fun draw(scope: DrawScope, color: Color) = scope.withTransform({
        translate(box.center.x, box.center.y)
        if (!across) rotate(90f, Offset.Zero)
    }) {
        lines.forEachIndexed { i, line ->
            val middle = ((i - (lines.size - 1) / 2.0) * high * Spines.LINE_HEIGHT).toFloat()
            drawText(line, color, Offset(-line.size.width / 2f, middle - line.size.height / 2f))
        }
    }
}

/** What's printed on a spine, and the light on it. */
private class Face(private val layout: SpineLayout, private val paint: SpinePaint, private val shelf: Float) {
    // Jackets and blocks carry lettering or have it beside them, so theirs is the accent that reads.
    private val accent = if (layout.binding == SpineBinding.Jacket || layout.binding == SpineBinding.Block) paint.plate else paint.accent

    fun DrawScope.print(mark: SpineMark) {
        val box = mark.box.on(shelf)
        val least = 0.8f * density
        val line = Size(box.width, max(least, box.height))
        when (mark.kind) {
            // Gilt catches the light left of center.
            MarkKind.Rule -> drawRect(Brush.horizontalGradient(0f to hex(accent, -0.18f), 0.3f to hex(accent, 0.34f), 0.58f to hex(accent), 1f to hex(accent, -0.2f), startX = box.left, endX = box.right), box.topLeft, line)
            MarkKind.Hairline -> drawRect(hex(paint.ink).copy(alpha = 0.6f), box.topLeft, line)
            MarkKind.Block, MarkKind.Stripe -> drawRect(hex(accent), box.topLeft, Size(max(1.6f * density, box.width), box.height))
            MarkKind.Band -> {
                shadeUnder(box, shelf * 0.019f, 0.4f)
                drawRect(Brush.verticalGradient(0f to hex(paint.base, 0.26f), 0.45f to hex(paint.base, 0.06f), 1f to hex(paint.base, -0.4f), startY = box.top, endY = box.bottom), box.topLeft, box.size)
            }
            MarkKind.Label -> {
                val edge = 0.75f * density
                drawRect(Color.Black.copy(alpha = 0.3f), box.topLeft - Offset(edge, 0f), Size(box.width + 2 * edge, box.height + 2 * edge))
                drawRect(hex(paint.paper), box.topLeft, box.size)
                val wide = max(0.6f * density, shelf * 0.0045f)
                val frame = box.deflate(shelf * 0.011f + wide / 2)
                drawRect(hex(paint.paperInk).copy(alpha = 0.45f), frame.topLeft, frame.size, style = Stroke(wide))
            }
            MarkKind.Diamond -> drawPath(turned(box), hex(accent))
            MarkKind.Lozenge -> {
                val wide = max(least, shelf * 0.0065f)
                drawPath(turned(box.deflate(wide / 2)), hex(accent), style = Stroke(wide))
            }
            MarkKind.Dot -> drawOval(hex(accent), box.topLeft, box.size)
        }
    }

    private fun DrawScope.shadeUnder(box: Rect, tall: Float, dark: Float) =
        drawRect(Brush.verticalGradient(listOf(Color.Black.copy(alpha = dark), Color.Transparent), box.bottom, box.bottom + tall), box.bottomLeft, Size(box.width, tall))

    /** A square standing on its corner. */
    private fun turned(box: Rect) = Path().apply {
        val half = box.width / 2 * sqrt(2f)
        val (x, y) = box.center
        moveTo(x, y - half)
        lineTo(x + half, y)
        lineTo(x, y + half)
        lineTo(x - half, y)
        close()
    }

    /**
     * Over everything, from the upper left. Down: the lit edge at the head, the caps, and a little
     * dark toward the board. Across: the shade of the book before it, the joint, the shine of a round
     * back, the far joint.
     */
    fun DrawScope.light() {
        val smooth = layout.binding.smooth
        fun dark(alpha: Float) = Color.Black.copy(alpha = alpha)
        fun lit(alpha: Float) = Color.White.copy(alpha = alpha)
        drawRect(Brush.verticalGradient(
            0f to lit(0.3f), shelf * 0.008f / size.height to lit(0.1f), shelf * 0.014f / size.height to dark(0.2f), shelf * 0.034f / size.height to dark(0f),
            0.72f to dark(0f), 1 - shelf * 0.012f / size.height to dark(0.2f), 1f to dark(0.42f),
        ))
        val joint = ((size.width * 0.07f).coerceIn(1.2f * density, 3 * density) / size.width).coerceAtMost(0.2f)
        drawRect(Brush.horizontalGradient(
            0f to dark(0.42f), joint to dark(0.1f), 0.26f to lit(if (smooth) 0.1f else 0.2f), 0.46f to lit(0.04f), 0.7f to dark(0.08f), 1 - joint to dark(if (smooth) 0.24f else 0.34f), 1f to dark(0.5f),
        ))
    }
}
