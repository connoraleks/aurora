package live.bookworms.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.math.min
import kotlin.math.roundToInt
import live.bookworms.app.data.Look
import live.bookworms.rules.AppTheme
import live.bookworms.rules.Mode
import live.bookworms.rules.PageTheme

// What Theme and colors draws each choice with (ThemeChoices.swift and ProfileSpaceViews.swift on the iPhone).

private val Swatch = RoundedCornerShape(8.dp)

/** A theme as two colors: its backdrop, with a dot of its accent. */
@Composable
fun ReadySwatch(theme: PageTheme) {
    val mode = Theme.card.mode
    val backdrop = backdrop(theme, mode)
    Box(Modifier.fillMaxWidth().height(36.dp).clip(Swatch).drawBehind { drawRect(backdrop(size.width, size.height)) }, Alignment.BottomEnd) {
        Box(Modifier.padding(5.dp).size(16.dp).background(Theme.card.surfaceRaised, CircleShape).padding(2.dp).background(color(AppTheme.accentTone(theme, mode)), CircleShape))
    }
}

/** A scrap of the page in Night or Paper, or half in each when the phone decides. */
@Composable
fun ModeSwatch(key: String) = Row(Modifier.fillMaxWidth().height(40.dp).clip(Swatch).border(1.dp, Theme.card.line, Swatch)) {
    for (mode in Mode.entries) {
        if (key == (if (mode == Mode.Night) "paper" else "night")) continue
        val colors = remember(mode) { ThemeColors.of(mode) }
        Column(Modifier.weight(1f).fillMaxHeight().background(colors.bg).padding(horizontal = 10.dp), Arrangement.spacedBy(6.dp, Alignment.CenterVertically)) {
            Line(colors.ink, 24.dp, 5.dp)
            Line(colors.inkFaint, height = 5.dp)
        }
    }
}

/** A scrap of your page with one card on it. */
@Composable
fun CardSwatch(theme: PageTheme) {
    val worn = worn(theme)
    Box(Modifier.fillMaxWidth().height(48.dp).clip(Swatch).page(theme, worn, lit = true).border(1.dp, Theme.card.line, Swatch).padding(10.dp)) {
        Column(
            Modifier.fillMaxWidth().fillMaxHeight().background(worn.card.surface, Corner).border(1.dp, worn.card.lineStrong, Corner).padding(horizontal = 8.dp),
            Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
        ) {
            Line(worn.card.ink, 36.dp, 4.dp)
            Line(worn.card.inkFaint, height = 4.dp)
        }
    }
}

private val Corner = RoundedCornerShape(6.dp)

/** A small screen with the glow [style] gives: over the top, along the foot too, or none. [strength] is 1 as it comes. */
@Composable
fun GlowSwatch(theme: PageTheme, style: String, strength: Float) {
    val worn = worn(theme)
    val light = worn.card.accent
    // A backdrop with colors of its own stays whatever is picked here; the app's own look is all glow.
    Box(
        Modifier.fillMaxWidth().height(48.dp).clip(Swatch).page(theme, worn, lit = style == "cover").drawBehind {
            if (style == "plain") return@drawBehind
            soft(light.copy(alpha = min(1f, (if (style == "calm") 0.45f else 0.9f) * strength)), Offset(size.width / 2, 0f), 35.dp, 17.dp, blur = 16.dp)
            if (style == "cover") for (i in -1..1) soft(light.copy(alpha = min(1f, 0.6f * strength)), Offset(size.width / 2 + i * 28.dp.toPx(), size.height), 10.dp, 10.dp, blur = 9.dp)
        }.border(1.dp, Theme.card.line, Swatch),
    )
}

/**
 * How your page looks: its backdrop with the [cover]'s glow, its heading font, and a card with a
 * button and a link. It wears [theme] whether or not the app does.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ThemeSample(theme: PageTheme, status: String, look: Look, cover: GlowArt?) = Dressed(look, theme) {
    val worn = Theme.dress
    val shape = RoundedCornerShape(20.dp)
    val light = if (theme.backdrop == "glow") null else remember(cover) { cover?.top?.asImageBitmap() }
    val calm = if (look.backdropStyle != "calm") 1f else if (worn.wash == null) 0.4f else 0.55f
    val glow = if (look.backdropStyle == "plain") 0f else look.backdropIntensity / 100f * calm
    Column(
        Modifier.fillMaxWidth().clip(shape).page(theme, worn, lit = true).drawBehind {
            if (light != null) drawImage(light, dstSize = IntSize(size.width.roundToInt(), size.height.roundToInt()), alpha = min(1f, 0.6f * glow), blendMode = if (worn.wash == null) BlendMode.SrcOver else BlendMode.Color)
        }.border(1.dp, Theme.card.line, shape).padding(16.dp).semantics(mergeDescendants = true) {},
        Arrangement.spacedBy(12.dp),
    ) {
        Text("How your page looks", color = Theme.colors.ink, style = Theme.display(22))
        GlassPanel(Modifier.fillMaxWidth(), corner = 16.dp, padding = 14.dp) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(9.dp).background(Theme.colors.accent, CircleShape))
                    Text(status.ifEmpty { "Your status line" }, color = Theme.colors.ink, style = Theme.callout.copy(fontStyle = FontStyle.Italic))
                }
                Text("Small text on a card", color = Theme.colors.inkMuted, style = Theme.footnote)
                val strong = Theme.footnote.copy(fontWeight = FontWeight.SemiBold)
                FlowRow(Modifier.padding(top = 2.dp), Arrangement.spacedBy(12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Text("A button", Modifier.background(Theme.colors.primary, CircleShape).padding(horizontal = 14.dp, vertical = 7.dp), color = Theme.colors.primaryInk, style = strong)
                    Text("A link", Modifier.align(Alignment.CenterVertically), color = Theme.colors.accent, style = strong.copy(textDecoration = TextDecoration.Underline))
                }
            }
        }
    }
}

/** A piece of a page in [theme], or in the app's own look without one, with whatever is to be seen on it. */
@Composable
fun OnTheme(theme: PageTheme?, content: @Composable () -> Unit) = Dressed(Theme.look, theme) {
    val shape = RoundedCornerShape(20.dp)
    Box(Modifier.fillMaxWidth().clip(shape).page(theme ?: PageTheme(), Theme.dress, lit = true).border(1.dp, Theme.card.line, shape).padding(16.dp)) { content() }
}

/** What [theme] makes of Night or Paper, whichever this is in. */
@Composable
private fun worn(theme: PageTheme): Dress {
    val mode = Theme.card.mode
    return remember(theme, mode) { dress(theme, mode) }
}

/** The page's own fill. Without a color of its own it's the app's, under some of the app's own colors when it's [lit]. */
private fun Modifier.page(theme: PageTheme, worn: Dress, lit: Boolean): Modifier {
    val mode = worn.card.mode
    val aurora = backdrop(theme, mode)
    return drawBehind {
        val wash = worn.wash
        if (wash != null) {
            drawRect(Brush.linearGradient(wash, Offset.Zero, Offset(size.width, size.height)))
        } else {
            drawRect(worn.page.bg)
            if (lit) drawRect(aurora(size.width, size.height), alpha = AppTheme.glowOpacity(mode).toFloat())
        }
    }
}

/** A backdrop's own colors, before any is made to suit text: corner to corner, or the app's own from side to side. */
private fun backdrop(theme: PageTheme, mode: Mode): (Float, Float) -> Brush {
    val stops = AppTheme.stops(theme)?.map { color(it) } ?: ThemeColors.of(mode).aurora.let { own -> return { _, _ -> Brush.horizontalGradient(own) } }
    return { width, height -> Brush.linearGradient(stops, Offset.Zero, Offset(width, height)) }
}

/** A line of text, from afar. */
@Composable
private fun Line(color: Color, most: Dp = Dp.Unspecified, height: Dp) = Box(Modifier.widthIn(max = most).fillMaxWidth().height(height).background(color, CircleShape))

/** An ellipse with a blurred edge. */
private fun DrawScope.soft(color: Color, center: Offset, across: Dp, down: Dp, blur: Dp) {
    val radius = (across + blur).toPx()
    val inside = (across - blur).coerceAtLeast(0.dp) / (across + blur)
    val brush = Brush.radialGradient(0f to color, inside to color, (1 + inside) / 2 to color.copy(alpha = color.alpha / 2), 1f to color.copy(alpha = 0f), center = center, radius = radius)
    scale(1f, (down + blur) / (across + blur), center) { drawCircle(brush, radius, center) }
}
