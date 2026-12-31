package live.bookworms.app.design

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.AbsoluteRoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.toRect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.Image as CoilImage
import coil3.SingletonImageLoader
import coil3.asImage
import coil3.compose.AsyncImagePainter
import coil3.compose.asPainter
import coil3.compose.ConstraintsSizeResolver
import coil3.compose.rememberAsyncImagePainter
import coil3.compose.rememberConstraintsSizeResolver
import coil3.memory.MemoryCache
import coil3.request.ImageRequest
import coil3.toBitmap
import java.util.Locale

/**
 * A book's cover, everywhere in the app: two by three, or its title on a color when there's no
 * picture. A [small] one, up to 45 dp wide, needs only the smaller file. A [lit] one is a book on a
 * shelf rather than a picture: nearly square corners, a crease beside its spine, and a shadow close under it.
 * Behind others in a stack it casts less of that ([shadow]).
 */
@Composable
fun BookCover(title: String, author: String?, url: String?, modifier: Modifier = Modifier, small: Boolean = false, lit: Boolean = false, shadow: Float = 1f) {
    val shape = if (lit) BookShape else CoverShape
    val space = rememberConstraintsSizeResolver()
    Box(
        modifier.aspectRatio(2f / 3)
            .clearAndSetSemantics { contentDescription = if (author == null) title else "$title by $author" }
            .dropShadow(shape, if (lit) Shadow(radius = 11.dp, color = Color.Black, offset = DpOffset(5.dp, 5.dp), alpha = 0.42f * shadow) else Shadow(radius = 16.dp, color = Color.Black, offset = DpOffset(0.dp, 10.dp), alpha = 0.35f))
            .clip(shape)
            .then(if (lit) Modifier.booklight() else Modifier.border(1.dp, Theme.colors.line, shape))
            .then(space),
    ) { CoverArt(title, author, url, small, space) }
}

/** A cover's picture alone, filling its space. Until it's here, a smaller one of it that was already seen shows. [words] are the ones on a stand-in. */
@Composable
internal fun CoverArt(title: String, author: String?, url: String?, small: Boolean = false, space: ConstraintsSizeResolver, words: Boolean = true) {
    val context = LocalContext.current
    val painter = rememberAsyncImagePainter(remember(url, small) { ImageRequest.Builder(context).data(url?.let { coverAddress(it, small) }).size(space).build() })
    val state by painter.state.collectAsState()
    when (val now = state) {
        is AsyncImagePainter.State.Success -> Art(painter, now.result.image.run { width to height }) { now.result.image.toBitmap() }
        else -> {
            val seen = remember(url) { url?.let { seen(context, it) } }
            if (seen == null) StandIn(title, author, words = words) else Art(remember(seen) { seen.asPainter(context) }, seen.width to seen.height) { seen.toBitmap() }
        }
    }
}

/** Shows [image] for a cover until its own file is here. */
internal fun keepCover(context: Context, url: String, image: Bitmap) = keepImage(context, coverAddress(url), image)

internal fun keepImage(context: Context, address: String, image: Bitmap) {
    SingletonImageLoader.get(context).memoryCache?.set(MemoryCache.Key(address), MemoryCache.Value(image.asImage()))
}

/** This cover as it was last drawn, in either of its files. */
private fun seen(context: Context, url: String): CoilImage? = SingletonImageLoader.get(context).memoryCache?.let { cache ->
    listOf(false, true).firstNotNullOfOrNull { small -> cache[MemoryCache.Key(coverAddress(url, small))]?.image }
}

/**
 * A picture filling the cover. A wide one is usually a scan of the whole jacket, back, spine and
 * front, so its right side shows: the front. A square one is usually an audiobook's, whose title
 * runs edge to edge, so all of it shows, on a blurred copy of itself.
 */
@Composable
private fun Art(painter: Painter, size: Pair<Int, Int>, pixels: () -> Bitmap) {
    val shape = size.first / size.second.toFloat()
    if (shape in 0.9f..1.12f) {
        val soft = remember(painter, size) {
            val small = Bitmap.createScaledBitmap(pixels().copy(Bitmap.Config.ARGB_8888, false), 24, 24, true)
            soften(small, blur = 2f).asImageBitmap()
        }
        Image(soft, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = 0.75f)
        Image(painter, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
    } else {
        Image(painter, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alignment = if (shape > 1) Alignment.CenterEnd else Alignment.Center)
    }
}

/** A cover for a book without one: its title on a color of its own. Too small for words, only the color. */
@Composable
internal fun StandIn(title: String, author: String?, modifier: Modifier = Modifier, words: Boolean = true) {
    val (top, bottom) = remember(title) { coverTone(title) }
    BoxWithConstraints(modifier.fillMaxSize().background(Brush.verticalGradient(listOf(top, bottom))), contentAlignment = Alignment.BottomStart) {
        if (!words || maxWidth < 56.dp) return@BoxWithConstraints
        val narrow = maxWidth < 96.dp
        // It's a picture of a cover, so its words keep their size when the phone's text grows.
        val fixed = with(LocalDensity.current) { { size: Float -> size.dp.toSp() } }
        val most = if (narrow) 11f else 15f
        Column(Modifier.padding(if (narrow) 6.dp else 10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            BasicText(
                title, style = TextStyle(color = Color.White, fontFamily = Theme.serif, fontWeight = FontWeight.SemiBold, lineHeight = fixed(most * 1.2f)),
                maxLines = if (narrow) 4 else 3, overflow = TextOverflow.Ellipsis, autoSize = TextAutoSize.StepBased(fixed(most * 0.7f), fixed(most), 0.5.sp),
            )
            if (author != null && !narrow) {
                BasicText(
                    author.uppercase(Locale.getDefault()), maxLines = 1, overflow = TextOverflow.Ellipsis,
                    style = TextStyle(color = Color.White.copy(alpha = 0.7f), fontWeight = FontWeight.SemiBold, fontSize = fixed(8f), letterSpacing = fixed(1.2f)),
                )
            }
        }
    }
}

/** The light on a book that stands on a shelf: bright along its spine's edge, dark in the crease beside it, and a little shine across its top. */
private fun Modifier.booklight() = drawWithContent {
    drawContent()
    fun white(alpha: Float) = Color.White.copy(alpha = alpha)
    fun black(alpha: Float) = Color.Black.copy(alpha = alpha)
    drawRect(Brush.horizontalGradient(0f to white(0.26f), 0.02f to white(0.05f), 0.042f to black(0.3f), 0.06f to white(0.13f), 0.11f to white(0f)))
    drawRect(Brush.verticalGradient(0f to white(0.16f), 0.2f to white(0f), 0.2f to black(0f), 0.74f to black(0f), 1f to black(0.2f)))
}

/** A book's own: its spine is at the left in every language, as its cover is. */
internal val BookShape: Shape = AbsoluteRoundedCornerShape(3.dp, 5.dp, 5.dp, 3.dp)

/** Corners a tenth of the width, up to 10: a small cover in a row is a small book, not a pill. */
internal object CoverShape : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline =
        Outline.Rounded(RoundRect(size.toRect(), CornerRadius(minOf(with(density) { 10.dp.toPx() }, size.width / 10))))
}

/** That color, top then bottom: one hue for each title, the same on every phone (CoverArt.tone on the iPhone). */
fun coverTone(title: String): Pair<Color, Color> {
    var sum = 0
    for (letter in title.codePoints()) sum = (sum * 31 + letter) and 0xFFFF
    val hue = (sum % 360).toFloat()
    return Color.hsv(hue, 0.35f, 0.45f) to Color.hsv(hue, 0.45f, 0.14f)
}

private val openLibrary = Regex("https://covers\\.openlibrary\\.org/b/id/([0-9]{1,12})-([SML])\\.jpg")

/**
 * Where to load a cover from: Open Library's come from the website's own copies, which are nearer
 * and always up. Their middle size is 180 pixels wide, enough for a [small] one on any phone.
 */
fun coverAddress(url: String, small: Boolean = false): String = openLibrary.matchEntire(url)?.let {
    val (id, size) = it.destructured
    "https://bookworms.live/covers/ol/$id-${if (small && size == "L") "M" else size}.jpg"
} ?: url
