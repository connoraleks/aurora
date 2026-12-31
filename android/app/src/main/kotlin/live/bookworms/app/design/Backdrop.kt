package live.bookworms.app.design

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import coil3.imageLoader
import coil3.request.ImageRequest
import coil3.request.SuccessResult
import coil3.request.allowHardware
import coil3.toBitmap
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import live.bookworms.app.data.GlowBook
import live.bookworms.rules.Mode

/**
 * The page behind a whole screen, corner to corner: its color, lit by a soft glow. In the app's own
 * look that is the app's; with a theme, your books. "Calm" keeps only the first one, across the
 * top, and "plain" none (AmbientBackground and ThemeWashView on the iPhone). A page about one book is
 * lit by [own], its cover, on your theme's color.
 */
@Composable
fun Modifier.page(own: GlowArt? = null): Modifier {
    val dress = Theme.dress
    val look = Theme.look
    val theirs = Theme.glow
    val art = own ?: theirs
    val alone = own != null || theirs == null
    val shown by animateFloatAsState(if (art == null || art === GlowArt.Waiting) 0f else 1f, label = "glow")
    val top = remember(art) { art?.top?.asImageBitmap() }
    val shelf = remember(art) { art?.shelf.orEmpty().map { it.asImageBitmap() } }
    val brand = Theme.colors.glow
    return fillMaxSize().drawBehind {
        if (dress.wash == null) drawRect(dress.page.bg) else drawRect(Brush.linearGradient(dress.wash, Offset.Zero, Offset(size.width, size.height)))
        val scale = if (look.backdropStyle == "plain") 0f else look.backdropIntensity / 100f
        if (scale == 0f) return@drawBehind
        val full = look.backdropStyle == "cover"
        // Over a color the covers lend only their hue, and the color keeps its brightness, so text reads on any.
        val blend = if (dress.wash == null) BlendMode.SrcOver else BlendMode.Color
        if (full && dress.wash == null) layer(0.45f * scale) { glow(brand, whole = alone) }
        if (top != null) {
            val strength = scale * (if (dress.wash == null) 1f else 0.75f) * (if (full) 1f else if (dress.wash == null) 0.4f else 0.55f)
            layer(0.5f * strength, shown, blend) { drawImage(top, dstSize = IntSize(size.width.roundToInt(), (size.height * 0.6f).roundToInt())) }
        }
        if (full && shelf.isNotEmpty()) layer((if (dress.page.mode == Mode.Night) 0.55f else 0.2f) * scale, shown, blend) { shelf(shelf) }
    }
}

/** Draws [what] as one, [strength] strong at the most. */
private fun DrawScope.layer(strength: Float, shown: Float = 1f, blend: BlendMode = BlendMode.SrcOver, what: DrawScope.() -> Unit) = drawIntoCanvas { canvas ->
    canvas.saveLayer(Rect(Offset.Zero, size), Paint().apply { alpha = min(1f, strength) * shown; blendMode = blend })
    what()
    canvas.restore()
}

/** Your books' circles, spread along the foot and a little below it. */
private fun DrawScope.shelf(books: List<ImageBitmap>) {
    val circle = max(GlowArt.CIRCLE.dp.toPx(), size.width * GlowArt.CIRCLE_SHARE)
    val whole = circle * GlowArt.ROOM
    val room = (whole - circle) / 2
    books.forEachIndexed { i, book ->
        val at = Offset(size.width * (-0.06f + i / books.size.toFloat()) - room, size.height * 1.08f - circle - room)
        drawImage(book, dstOffset = IntOffset(at.x.roundToInt(), at.y.roundToInt()), dstSize = IntSize(whole.roundToInt(), whole.roundToInt()))
    }
}

/** The books' covers, blurred for [page], [led] by the first. Null when there are none, and nothing in it until they come. */
@Composable
fun rememberGlow(books: List<GlowBook>, led: Boolean = true): GlowArt? {
    if (books.isEmpty()) return null
    val context = LocalContext.current
    val screen = LocalWindowInfo.current.containerDpSize
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var art by remember { mutableStateOf(GlowArt.Waiting) }
    LaunchedEffect(books, led, screen) {
        // One that didn't come (no connection, say) is asked for again when you come back to the app.
        var missed = true
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            if (!missed) return@repeatOnLifecycle
            val covers = books.map { book -> book.coverUrl?.let { small(context, it) } }
            missed = books.indices.any { books[it].coverUrl != null && covers[it] == null }
            art = withContext(Dispatchers.Default) {
                GlowArt.of(books.mapIndexed { i, book -> covers[i] ?: tone(book.title) }, screen.width.value.toInt(), screen.height.value.toInt(), led)
            }
        }
    }
    return art
}

internal suspend fun small(context: Context, url: String): Bitmap? {
    val ask = ImageRequest.Builder(context).data(coverAddress(url)).size(96).allowHardware(false).build()
    return (context.imageLoader.execute(ask) as? SuccessResult)?.image?.toBitmap()
}

/** A book without a cover glows in its stand-in's color, and keeps its place. */
internal fun tone(title: String): Bitmap {
    val (top, bottom) = coverTone(title)
    return Bitmap.createBitmap(20, 30, Bitmap.Config.ARGB_8888).apply {
        for (y in 0 until height) for (x in 0 until width) setPixel(x, y, lerp(top, bottom, y / 29f).toArgb())
    }
}

/**
 * Three wide soft circles: one at the top start, one at the end's edge, one at the foot. Under your
 * books only the violet at the edge stays: the red and the amber would read as another book's.
 */
private fun DrawScope.glow(colors: List<Color>, whole: Boolean) {
    val w = size.width
    val h = size.height
    if (whole) softCircle(colors[0], Offset(w * 0.05f, 0f), w * 0.55f)
    softCircle(colors[1], Offset(w * 1.05f, h / 2 - w * 0.05f), w * 0.5f)
    if (whole) softCircle(colors[2], Offset(w * 0.3f, h), w * 0.45f)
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
