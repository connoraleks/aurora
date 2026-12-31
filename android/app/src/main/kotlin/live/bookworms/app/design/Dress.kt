package live.bookworms.app.design

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import live.bookworms.rules.AppTheme
import live.bookworms.rules.Mode
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Place
import live.bookworms.rules.Tokens

/**
 * Everything your theme makes of the app. On a page in a color you picked, text straight on it and
 * text on its cards differ ([page] and [card]); everywhere else the two are the same.
 */
@Immutable
data class Dress(
    val page: ThemeColors,
    val card: ThemeColors,
    /** The page's own color, from its top left to its bottom right. Null for a glow alone. */
    val wash: List<Color>?,
    val headings: FontFamily,
    /** What's behind your shelves, where they have a back. */
    val shelf: ShelfTones,
)

/** What a theme's headings are written in. */
fun headings(font: String): FontFamily = when (font) {
    "sans" -> FontFamily.Default
    "rounded" -> Theme.rounded
    "mono" -> FontFamily.Monospace
    else -> Theme.serif
}

/** "#rrggbb", as the rules write colors. */
fun color(hex: String, alpha: Double = 1.0): Color = Color(0xFF000000 or hex.drop(1).toLong(16)).copy(alpha = alpha.toFloat())

/** [firm]: the phone was asked for more contrast. */
fun dress(theme: PageTheme?, mode: Mode, firm: Boolean = false): Dress {
    val worn = theme ?: PageTheme()
    val card = colors(worn, mode, if (mode == Mode.Night) Place.Night else Place.Paper, firm)
    val own = worn.backdropColor?.takeIf { worn.backdrop == "custom" }
    return Dress(
        // What stands on the page is still filled like a card.
        page = own?.let { colors(worn, AppTheme.textMode(it), Place.Page, firm).copy(bg = card.bg, surface = card.surface, surfaceRaised = card.surfaceRaised) } ?: card,
        card = card,
        wash = AppTheme.pageColors(worn, mode)?.map(::color),
        headings = headings(worn.font),
        shelf = color(AppTheme.shelfBack(worn, mode)).let { back ->
            ShelfTones(back, color(AppTheme.shelfColor(worn, mode)), AppTheme.shelfHaze(worn, mode)?.color() ?: back.copy(alpha = AppTheme.SHELF_HAZE.toFloat()))
        },
    )
}

/** The colors in one place, from the app's own up: the theme's fills, then its text, then its accent. */
private fun colors(theme: PageTheme, mode: Mode, place: Place, firm: Boolean): ThemeColors {
    val night = mode == Mode.Night
    var colors = ThemeColors.of(mode)
    if (firm) {
        val f = if (night) Tokens.highContrastNight else Tokens.highContrastPaper
        colors = colors.copy(line = Color(f.line), lineStrong = Color(f.lineStrong), fieldEdge = Color(f.fieldEdge), inkMuted = Color(f.inkMuted), inkFaint = Color(f.inkFaint))
    }
    if (AppTheme.pageColors(theme, mode) != null) {
        val plain = AppTheme.pagePlain(theme, mode)
        colors = colors.copy(bg = color(plain.bg), surfaceRaised = color(plain.raised))
    }
    val pane = AppTheme.cardPane(theme, mode)?.let { (base, share) -> color(base, share) }
    colors = colors.copy(surface = pane ?: AppTheme.cardFill(theme, mode)?.let(::color) ?: colors.surface)

    val tones = AppTheme.textTones(theme, place)
    if (AppTheme.isWashed(theme)) {
        val w = if (night) Tokens.washedNight else Tokens.washedPaper
        colors = colors.copy(
            surfaceSunken = Color(w.surfaceSunken), fieldEdge = Color(w.fieldEdge), inkMuted = Color(w.inkMuted), inkFaint = Color(w.inkFaint),
            success = Color(w.success), warning = Color(w.warning), danger = Color(w.danger), focus = Color(w.focus),
        )
    }
    if (tones != null) {
        colors = colors.copy(
            ink = color(tones.ink), inkMuted = color(tones.ink, tones.muted), inkFaint = color(tones.ink, tones.faint), fieldEdge = color(tones.ink, tones.edge),
            surfaceSunken = colors.surfaceSunken.copy(alpha = tones.sunken.toFloat()),
            success = color(tones.success), warning = color(tones.warning), danger = color(tones.danger), focus = color(tones.focus),
        )
    }

    val resolved = AppTheme.resolveAccent(theme) ?: return colors
    val accent = resolved.page?.takeIf { place == Place.Page } ?: if (night) resolved.night else resolved.paper
    val hover = AppTheme.hover(accent, mode)
    val soft = when {
        // Over a color, Night's soft tint is a deep shade of the accent, so accent text reads on it.
        AppTheme.isWashed(theme) || !night -> color(AppTheme.softColor(accent, mode), tones?.soft?.takeIf { place == Place.Page } ?: AppTheme.soft(mode))
        else -> color(accent, 0.16)
    }
    return colors.copy(
        accent = color(accent), accentHover = color(hover), accentSoft = soft, primary = color(accent), primaryInk = colors.accentInk,
        aurora = listOf(color(accent), color(accent), color(hover)),
    )
}
