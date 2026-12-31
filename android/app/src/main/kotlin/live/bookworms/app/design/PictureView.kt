package live.bookworms.app.design

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.createFontFamilyResolver
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import java.io.ByteArrayOutputStream
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import live.bookworms.app.R
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ReadyPicture

/**
 * A ready-made profile picture, drawn live. Everywhere else it is the person's saved image in an
 * [Avatar], like any photo. [decorative]: what it's in says its name.
 */
@Composable
fun PictureView(picture: ReadyPicture, modifier: Modifier = Modifier, decorative: Boolean = false) {
    val drawings = Drawings.of(LocalContext.current)
    val words = if (decorative) Modifier.clearAndSetSemantics {} else Modifier.semantics {
        contentDescription = drawings.label(picture)
        role = Role.Image
    }
    Box(
        modifier.aspectRatio(1f).then(words)
            .pictureCircle()
            .drawBehind { with(drawings) { draw(picture) } },
    )
}

/** Somebody's picture, or the first letter of their name. Whatever stands beside it says who it is. */
@Composable
fun Avatar(url: String?, name: String, modifier: Modifier = Modifier, /** The whole square of it, for a frame. */ framed: Boolean = false) {
    Box((if (framed) modifier else modifier.aspectRatio(1f).pictureCircle()).background(Theme.card.surfaceRaised).background(Theme.colors.accentSoft), contentAlignment = Alignment.Center) {
        BoxWithConstraints(Modifier.fillMaxSize().clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
            // A share of the circle, so it doesn't grow with the phone's text.
            val size = with(LocalDensity.current) { (maxWidth * 0.55f).toSp() }
            Text(initial(name), color = Theme.colors.accent, style = TextStyle(fontFamily = Theme.serif, fontWeight = FontWeight.SemiBold, fontSize = size))
        }
        if (url != null) AsyncImage(url, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
    }
}

internal fun initial(name: String): String {
    val start = name.trim()
    return if (start.isEmpty()) "?" else start.substring(0, start.offsetByCodePoints(0, 1)).uppercase(Locale.getDefault())
}

/** How every profile picture is cropped: round, with a hairline, so a pale one still has an edge on a pale page. */
@Composable
internal fun Modifier.pictureCircle() = clip(CircleShape).border(1.dp, Theme.colors.line, CircleShape)

/** A thin gold frame around a portrait. */
@Composable
internal fun Modifier.pictureFrame(): Modifier {
    val outer = RoundedCornerShape(5.dp)
    return dropShadow(outer, Shadow(radius = 6.dp, color = Color.Black, offset = DpOffset(0.dp, 3.dp), alpha = 0.4f)).background(goldFrame, outer).padding(3.dp).clip(RoundedCornerShape(3.dp))
}

/** Shows [file], the image just sent there, for [url] until it's asked for again. */
internal suspend fun keepPicture(context: Context, url: String, file: ByteArray) = withContext(Dispatchers.Default) {
    BitmapFactory.decodeByteArray(file, 0, file.size)?.let { keepImage(context, url, it) }
}

/** An image to keep as your picture ([live.bookworms.app.settings.MyPicture]). */
object PictureFile {
    internal const val SIDE = 512

    /** The same file the website and the iPhone make: the whole square, not the circle. */
    suspend fun png(context: Context, picture: ReadyPicture): ByteArray {
        val drawings = Drawings.of(context)
        return png { with(drawings) { draw(picture) } }
    }

    /** On its paper to the corners. It's mostly seen small, so it's drawn as a small one is. */
    suspend fun png(context: Context, plate: Bookplate): ByteArray {
        val drawings = PlateDrawings.of(context)
        val measurer = TextMeasurer(createFontFamilyResolver(context), Density(1f), LayoutDirection.Ltr)
        return png {
            drawRect(color(Bookplate.PAPER))
            scale(plate.frame.scale.toFloat()) { with(drawings) { draw(plate, measurer, small = true) } }
        }
    }

    private suspend fun png(draw: DrawScope.() -> Unit): ByteArray = withContext(Dispatchers.Default) {
        val image = ImageBitmap(SIDE, SIDE)
        CanvasDrawScope().draw(Density(1f), LayoutDirection.Ltr, Canvas(image), Size(SIDE.toFloat(), SIDE.toFloat()), draw)
        ByteArrayOutputStream().also { image.asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    }
}

/** The twelve drawings and their colors, made from the website's (`npm run tokens`). */
internal class Drawings private constructor(source: Source) {
    @Serializable
    class Source(val labels: Map<String, String>, val colors: Map<String, String>, val art: Map<String, List<Layer>>, val paints: Map<String, Map<String, String>>, val shownIn: Map<String, String>)

    /** [fill] and [stroke] name one of the picture's paints, or a color of their own. */
    @Serializable
    class Layer(val d: String, val fill: String? = null, val stroke: String? = null, val width: Float = 1f, val opacity: Float = 1f)

    private val labels = source.labels
    private val colors = source.colors
    private val paints = source.paints
    private val art: Map<String, List<Pair<Layer, Path>>> = source.art.mapValues { (_, layers) -> layers.map { it to PathParser().parsePathString(it.d).toPath() } }

    /** Every drawing, in the color it looks best in. */
    val all: List<ReadyPicture> = source.shownIn.map { (picture, color) -> ReadyPicture(picture, color) }

    fun name(picture: String) = labels.getValue(picture)
    fun colorName(color: String) = colors.getValue(color)

    /** What a drawing in this color stands on. */
    fun back(color: String): Color = color(paints.getValue(color).getValue("back"))

    /** "Cat on brick". */
    fun label(picture: ReadyPicture) = "${labels[picture.picture]} on ${colors[picture.color]?.lowercase(Locale.ROOT)}"

    fun DrawScope.draw(picture: ReadyPicture) {
        val own = paints.getValue(picture.color)
        fun paint(name: String): Color = color(own[name] ?: name)
        drawRect(paint("back"))
        scale(size.minDimension / BOX, Offset.Zero) {
            for ((layer, path) in art.getValue(picture.picture)) {
                layer.fill?.let { drawPath(path, paint(it), layer.opacity) }
                layer.stroke?.let { drawPath(path, paint(it), layer.opacity, Stroke(layer.width, cap = StrokeCap.Round, join = StrokeJoin.Round)) }
            }
        }
    }

    companion object {
        /** The drawings' own size. */
        private const val BOX = 100f

        @Volatile private var read: Drawings? = null

        fun of(context: Context): Drawings = read ?: synchronized(this) {
            read ?: Drawings(Json.decodeFromString<Source>(context.resources.openRawResource(R.raw.profile_pictures).use { it.readBytes().decodeToString() })).also { read = it }
        }
    }
}
