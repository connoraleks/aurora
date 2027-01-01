package live.bookworms.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.innerShadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.rememberConstraintsSizeResolver
import live.bookworms.app.library.label
import live.bookworms.rules.AppTheme
import live.bookworms.rules.BoardColors
import live.bookworms.rules.LabelColors
import live.bookworms.rules.Percent
import live.bookworms.rules.SecondLine
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.Tint

/** How your bookcase is built, for every page with books on shelves. */
val LocalShelfLook = compositionLocalOf { ShelfLook() }

/** Light text on any back, by night and by day. */
fun shelfInk(strength: Float = 1f): Color = color(AppTheme.SHELF_INK, strength.toDouble())

fun Tint.color(): Color = color(color, alpha)

/** What your theme makes of a shelf's back: a deep shade of the page and one of your cards, and the soft shade over the page. */
@Immutable
data class ShelfTones(val back: Color, val color: Color, val haze: Color)

/**
 * The board under a row of books (ShelfFace on the iPhone): tall, with a label under each, or thin,
 * with their stars or names on the page below. Labels and names grow with the [text] up to [MOST_TEXT]; past
 * it a cover's width holds no more than a few letters.
 */
@Immutable
data class ShelfFace(val board: BoardColors, val labels: LabelColors, val edge: ShelfEdge, val mirrors: Boolean, val text: Float) {
    val labelHeight: Dp = (32 * text.coerceAtLeast(1f)).dp
    val height: Dp = if (edge == ShelfEdge.Labels) Above + labelHeight + Below else Thin

    companion object {
        const val MOST_TEXT = 1.6f
        val Above = 7.dp
        val Below = 5.dp
        val Thin = 11.dp

        /** How far a board reaches past its books on each side. */
        val Past = 6.dp

        /** Null without a style: then there are no boards. */
        fun of(look: ShelfLook, text: Float): ShelfFace? {
            return ShelfFace(look.style.board ?: return null, look.style.labels ?: return null, look.edge, look.style == ShelfStyle.Glass, text.coerceAtMost(MOST_TEXT))
        }
    }
}

/** What's behind the books of a shelf with a style: a soft shade around each, or a panel from [from] down to [to], in planks or plain. */
@Immutable
data class BackPaint(val kind: Kind, val from: Color, val to: Color, /** What the soft shade is drawn in. */ val haze: Color) {
    enum class Kind { Haze, Panel, Planks }

    /** How far it rises above what stands there. */
    val rise: Dp = if (kind == Kind.Haze) 18.dp else 12.dp

    companion object {
        /** Null without a style, or with no back. */
        fun of(look: ShelfLook, tones: ShelfTones): BackPaint? {
            val wood = look.style.wood ?: return null
            return when (look.back) {
                ShelfBack.None -> null
                ShelfBack.Wood -> color(wood.first).let { BackPaint(Kind.Planks, it, color(wood.second), it) }
                ShelfBack.Blur -> BackPaint(Kind.Haze, tones.back, lit(tones.back), tones.haze)
                ShelfBack.Color -> BackPaint(Kind.Panel, tones.color, lit(tones.color), tones.haze)
            }
        }

        private fun lit(color: Color) = lerp(color, Color.White, 0.08f)
    }
}

/** A board: the light along its top, its front, the dark edge under it, and its shadow. */
fun DrawScope.board(colors: BoardColors, at: Rect, night: Boolean) {
    val fall = 12.dp.toPx()
    val shade = if (night) 0.45f else 0.22f
    drawRect(
        Brush.verticalGradient(0f to Color.Black.copy(alpha = shade), 0.35f to Color.Black.copy(alpha = shade * 0.6f), 1f to Color.Transparent, startY = at.bottom, endY = at.bottom + fall),
        Offset(at.left + 2.dp.toPx(), at.bottom), Size(at.width - 4.dp.toPx(), fall),
    )
    clipPath(Path().apply { addRoundRect(RoundRect(at, CornerRadius(2.dp.toPx()))) }) {
        drawRect(Brush.verticalGradient(listOf(colors.from.color(), colors.to.color()), at.top, at.bottom), at.topLeft, at.size)
        drawRect(colors.top.color(), at.topLeft, Size(at.width, 2.dp.toPx()))
        drawRect(colors.edge.color(), Offset(at.left, at.bottom - 1.dp.toPx()), Size(at.width, 1.dp.toPx()))
    }
}

/** A panel behind one row, when the back is one. [joined]: it goes on from the row above, without a top edge of its own. */
fun DrawScope.shelfPanel(paint: BackPaint, at: Rect, joined: Boolean) {
    val planks = paint.kind == BackPaint.Kind.Planks
    val corner = if (joined) CornerRadius.Zero else CornerRadius(6.dp.toPx())
    clipPath(Path().apply { addRoundRect(RoundRect(at, topLeft = corner, topRight = corner)) }) {
        drawRect(Brush.verticalGradient(listOf(paint.from, paint.to), at.top, at.bottom), at.topLeft, at.size)
        if (planks) {
            val one = 1.dp.toPx()
            var x = at.left + 57 * one
            while (x < at.right) {
                drawRect(Color.Black.copy(alpha = 0.28f), Offset(x, at.top), Size(one, at.height))
                drawRect(Color.White.copy(alpha = 0.04f), Offset(x + one, at.top), Size(one, at.height))
                x += 58 * one
            }
            // A little warm light where the books stand.
            val middle = Offset(at.center.x, at.top + at.height * 0.7f)
            val reach = at.width * 0.75f
            scale(1f, at.height / at.width, middle) { drawCircle(Brush.radialGradient(listOf(Color(0xFFFFCD8C).copy(alpha = 0.12f), Color.Transparent), middle, reach), reach, middle) }
        }
        // What the shelf above and the sides cast on it.
        val fall = 28.dp.toPx()
        drawRect(Brush.verticalGradient(listOf(Color.Black.copy(alpha = if (planks) 0.42f else 0.36f), Color.Transparent), at.top, at.top + fall), at.topLeft, Size(at.width, fall))
        val side = Color.Black.copy(alpha = if (planks) 0.34f else 0.26f)
        val in14 = 14.dp.toPx()
        drawRect(Brush.horizontalGradient(listOf(side, Color.Transparent), at.left, at.left + in14), at.topLeft, Size(in14, at.height))
        drawRect(Brush.horizontalGradient(listOf(Color.Transparent, side), at.right - in14, at.right), Offset(at.right - in14, at.top), Size(in14, at.height))
    }
}

/** Text in here grows no further than a label can hold. */
@Composable
fun LabelText(face: ShelfFace, content: @Composable () -> Unit) = CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, face.text), content = content)

/** The label set into a board under what stands there: its name, then stars, how far you are, or a few words. Where those have to stay [whole], what's at the end makes way for them. */
@Composable
fun EdgeLabel(label: ShelfLabel, face: ShelfFace, modifier: Modifier = Modifier, whole: Boolean = false) = LabelText(face) {
    val shape = RoundedCornerShape(3.dp)
    val quiet = face.labels.quiet.color()
    val star = face.labels.star.color()
    val words = TextStyle(fontSize = 11.sp, lineHeight = 13.sp)
    Column(
        modifier.padding(top = ShelfFace.Above, bottom = ShelfFace.Below).fillMaxWidth().height(face.labelHeight).background(face.labels.fill.color(), shape)
            // Sunk into the wood: a shadow along its top, and a little light under it.
            .innerShadow(shape, Shadow(radius = 3.dp, color = Color.Black, offset = DpOffset(0.dp, 1.dp), alpha = 0.45f))
            .border(1.dp, Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color.White.copy(alpha = 0.14f)), shape)
            .padding(horizontal = 6.dp),
        verticalArrangement = Arrangement.spacedBy(1.dp, Alignment.CenterVertically),
    ) {
        Text(
            buildAnnotatedString {
                label.number?.let { withStyle(SpanStyle(color = quiet, fontWeight = FontWeight.Normal)) { append("$it ") } }
                append(label.title)
            },
            color = face.labels.ink.color(), maxLines = 1, overflow = TextOverflow.Ellipsis, style = words.copy(fontWeight = FontWeight.SemiBold),
        )
        // One height for stars, line and words, so the names along a shelf stand level.
        val end = label.end
        val second = label.second
        if (whole && end != null && second is SecondLine.Text) return@Column FlowRow(Modifier.fillMaxWidth().height(face.labelHeight * 0.42f), Arrangement.SpaceBetween, itemVerticalAlignment = Alignment.CenterVertically, maxLines = 1) {
            Text(second.text, Modifier.padding(end = 4.dp), color = quiet, maxLines = 1, style = words)
            Text(end, color = quiet, maxLines = 1, softWrap = false, style = words)
        }
        Row(Modifier.fillMaxWidth().height(face.labelHeight * 0.42f), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
            label.who?.let { Avatar(it.avatarUrl, it.displayName, Modifier.size(face.labelHeight * 0.42f)) }
            when (second) {
                is SecondLine.Stars -> Stars(second.rating, Modifier.weight(1f, fill = false), size = 10.dp * face.text, on = star, off = quiet.copy(alpha = 0.7f))
                is SecondLine.Progress -> {
                    ProgressLine(second.percent, Modifier.weight(1f), fill = Brush.horizontalGradient(listOf(star, star)), track = quiet.copy(alpha = 0.28f))
                    Text(Percent.text(second.percent), color = quiet, maxLines = 1, style = words)
                }
                is SecondLine.Text -> Text(second.text, Modifier.weight(1f, fill = false), color = quiet, maxLines = 1, overflow = TextOverflow.Ellipsis, style = words)
            }
            end?.let {
                Spacer(Modifier.weight(0.001f))
                Text(it, color = quiet, maxLines = 1, softWrap = false, style = words)
            }
        }
    }
}

/** What stands on the page under a thin board with names: its number, its name, and how many are in a stack. */
@Composable
fun ThinName(face: ShelfFace, number: String?, title: String, count: Int?) = LabelText(face) {
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp)) {
        number?.let { Text(it, Modifier.alignByBaseline(), color = Theme.colors.inkMuted, maxLines = 1, style = Theme.footnote) }
        Text(title, Modifier.weight(1f).alignByBaseline(), color = Theme.colors.ink, maxLines = if (face.wraps) 2 else 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        count?.let { Text("$it", Modifier.alignByBaseline(), color = Theme.colors.inkMuted, maxLines = 1, style = Theme.footnote) }
    }
}

/** The largest text gets a second line for a name. */
val ShelfFace.wraps: Boolean get() = text >= 1.5f

/** A book in the glass board under it: its cover again, upside down and fading, behind the label (CoverReflection on the iPhone). */
@Composable
fun CoverMirror(title: String, url: String?, tall: Dp) {
    val space = rememberConstraintsSizeResolver()
    Box(
        Modifier.padding(top = 2.dp).fillMaxWidth().height(tall - 2.dp).clipToBounds().clearAndSetSemantics {}.graphicsLayer { alpha = 0.8f; compositingStrategy = CompositingStrategy.Offscreen }
            .drawWithContent {
                drawContent()
                drawRect(Brush.verticalGradient(listOf(Color.Black, Color.Transparent)), blendMode = BlendMode.DstIn)
            },
    ) { Box(Modifier.fillMaxWidth().wrapContentHeight(Alignment.Top, unbounded = true).aspectRatio(2f / 3).graphicsLayer { scaleY = -1f }.then(space)) { CoverArt(title, null, url, space = space, words = false) } }
}
