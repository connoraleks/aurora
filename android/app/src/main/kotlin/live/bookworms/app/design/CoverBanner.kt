package live.bookworms.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import coil3.compose.rememberConstraintsSizeResolver
import kotlin.math.ceil
import live.bookworms.rules.SpaceBook

private val CoverWide = 64.dp
private val CoverHigh = 96.dp
private val Gap = 8.dp

/** How far the rows start outside the card, so that leaning leaves no corner bare. */
private val StartsLeft = 40.dp
private val StartsAbove = 20.dp

/** The card at the top of a page, with its [books] across it as far down as [high]. Without them a strip of the page's accent is there. */
@Composable
internal fun CoverCard(books: List<SpaceBook>, high: Dp, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val shape = RoundedCornerShape(28.dp)
    val accent = Theme.card.accent
    Box(modifier.fillMaxWidth().clip(shape).background(Theme.card.surface).border(1.dp, accent.copy(alpha = 0.45f), shape)) {
        if (books.isNotEmpty()) CoverBanner(books, high) else Box(Modifier.fillMaxWidth().height(4.dp).background(accent))
        OnCard(content)
    }
}

/** Two leaning rows of covers across the top of a card, that fade above the name on it. The books themselves are further down the page. */
@Composable
private fun CoverBanner(books: List<SpaceBook>, high: Dp) = BoxWithConstraints(
    Modifier.fillMaxWidth().height(high).clearAndSetSemantics {}
        .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen; alpha = 0.92f; clip = true }
        .drawWithContent {
            drawContent()
            drawRect(Brush.verticalGradient(0.2f to Color.Black, 0.62f to Color.Black.copy(alpha = 0.55f), 1f to Color.Transparent), blendMode = BlendMode.DstIn)
        },
) {
    val across = ceil((maxWidth + StartsLeft * 2) / (CoverWide + Gap)).toInt()
    // A short list goes round again. The second row carries on from the first, moved along when that would put every book under itself.
    val shift = if (across % books.size == 0) books.size / 2 else 0
    Column(
        Modifier.wrapContentSize(Alignment.TopStart, unbounded = true).offset(-StartsLeft, -StartsAbove).graphicsLayer {
            rotationZ = -5f
            transformOrigin = TransformOrigin(0.2f, 0f)
        },
        Arrangement.spacedBy(Gap),
    ) {
        for (row in 0..1) Row(horizontalArrangement = Arrangement.spacedBy(Gap)) {
            for (place in 0 until across) BannerCover(books[(place + row * (across + shift)) % books.size])
        }
    }
}

@Composable
private fun BannerCover(book: SpaceBook) {
    val shape = RoundedCornerShape(4.dp)
    val space = rememberConstraintsSizeResolver()
    Box(Modifier.size(CoverWide, CoverHigh).dropShadow(shape, Shadow(radius = 6.dp, color = Color.Black, offset = DpOffset(0.dp, 2.dp), alpha = 0.4f)).clip(shape).then(space)) {
        CoverArt(book.title, null, book.coverUrl, space = space, words = false)
    }
}
