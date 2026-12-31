package live.bookworms.app.design

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.sp
import kotlinx.serialization.json.Json
import live.bookworms.app.R
import live.bookworms.rules.Bookplate
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.PlateTone

/**
 * Somebody's bookplate: their frame, ink, drawing and initials, printed the same on every theme.
 * A small one that has both shows the drawing alone. [decorative]: a name beside it says whose it is.
 */
@Composable
fun BookplateView(plate: Bookplate, modifier: Modifier = Modifier, owner: String? = null, decorative: Boolean = false) {
    val drawings = PlateDrawings.of(LocalContext.current)
    val measurer = rememberTextMeasurer()
    val words = if (decorative) Modifier.clearAndSetSemantics {} else Modifier.semantics {
        contentDescription = plate.label(owner)
        role = Role.Image
    }
    Spacer(modifier.aspectRatio(1f).then(words).drawBehind { with(drawings) { draw(plate, measurer, small = size.minDimension.toDp().value < Bookplate.SMALL) } })
}

/** A bookplate as a picture of somebody: whole inside the circle, on its own paper. */
@Composable
fun PictureView(plate: Bookplate, modifier: Modifier = Modifier) {
    Box(modifier.aspectRatio(1f).pictureCircle().background(color(Bookplate.PAPER)), contentAlignment = Alignment.Center) {
        BookplateView(plate, Modifier.fillMaxSize(plate.frame.scale.toFloat()))
    }
}

/** The thirty line drawings, made from the website's (`npm run tokens`). */
internal class PlateDrawings private constructor(source: Map<String, String>) {
    private val paths: Map<PlateMotif, Path> = PlateMotif.entries.associateWith { PathParser().parsePathString(source.getValue(it.key)).toPath() }

    /** Fills the square it's given. [small]: as it looks a thumbnail across, at any size. */
    fun DrawScope.draw(plate: Bookplate, measurer: TextMeasurer, small: Boolean) {
        fun of(tone: PlateTone): Color = color(if (tone == PlateTone.Paper) Bookplate.PAPER else plate.ink.color)
        val inside = of(plate.frame.tone)
        val layout = plate.layout(if (small) 0.0 else Bookplate.SMALL)
        val unit = size.minDimension / PLATE
        scale(unit, Offset.Zero) {
            for (piece in plate.frame.pieces(small)) drawRoundRect(
                of(piece.tone), Offset(piece.x.toFloat(), piece.y.toFloat()), Size(piece.side.toFloat(), piece.side.toFloat()), CornerRadius(piece.corner.toFloat()),
                piece.line?.let { Stroke(it.toFloat()) } ?: Fill,
            )
            val drawing = paths[plate.motif]
            layout.motif?.let { box ->
                withTransform({
                    translate(box.x.toFloat(), box.y.toFloat())
                    scale(box.size.toFloat() / MOTIF, box.size.toFloat() / MOTIF, Offset.Zero)
                }) { if (drawing != null) drawPath(drawing, inside, style = Stroke(box.stroke.toFloat(), cap = StrokeCap.Round, join = StrokeJoin.Round)) }
            }
        }
        // Measured at the size they're drawn, so that their edges are sharp.
        layout.initials?.let { box ->
            val style = TextStyle(inside, (box.size * unit).sp, FontWeight.SemiBold, fontFamily = Theme.serif, letterSpacing = (box.spacing * unit).sp)
            val word = measurer.measure(plate.initials, style, softWrap = false, maxLines = 1, density = Density(1f))
            drawText(word, topLeft = Offset(50 * unit - word.size.width / 2f, box.y.toFloat() * unit - word.size.height / 2f))
        }
    }

    companion object {
        /** A plate's own size, and a drawing's. */
        private const val PLATE = 100f
        private const val MOTIF = 24

        @Volatile private var read: PlateDrawings? = null

        fun of(context: Context): PlateDrawings = read ?: synchronized(this) {
            read ?: PlateDrawings(Json.decodeFromString(context.resources.openRawResource(R.raw.bookplate_motifs).use { it.readBytes().decodeToString() })).also { read = it }
        }
    }
}
