package live.bookworms.app.design

import android.view.Window
import android.app.UiModeManager
import android.os.Build
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.text.selection.LocalTextSelectionColors
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import live.bookworms.app.R
import live.bookworms.app.data.Look
import live.bookworms.rules.Mode
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Palette
import live.bookworms.rules.Tokens

/** Every color a screen may use. They come from the website's tokens (Tokens.kt) and your theme. */
@Immutable
data class ThemeColors(
    val mode: Mode,
    val bg: Color,
    val surface: Color,
    val surfaceRaised: Color,
    val surfaceSunken: Color,
    val line: Color,
    val lineStrong: Color,
    val fieldEdge: Color,
    val primary: Color,
    val primaryInk: Color,
    val ink: Color,
    val inkMuted: Color,
    val inkFaint: Color,
    val accent: Color,
    val accentHover: Color,
    val accentInk: Color,
    val accentSoft: Color,
    val success: Color,
    val warning: Color,
    val danger: Color,
    val focus: Color,
    val glow: List<Color>,
    /** Progress and rings, start to end. */
    val aurora: List<Color>,
) {
    companion object {
        fun of(mode: Mode): ThemeColors {
            val night = mode == Mode.Night
            val p: Palette = if (night) Tokens.night else Tokens.paper
            return ThemeColors(
                mode = mode,
                bg = Color(p.bg), surface = Color(p.surface), surfaceRaised = Color(p.surfaceRaised), surfaceSunken = Color(p.surfaceSunken),
                line = Color(p.line), lineStrong = Color(p.lineStrong), fieldEdge = Color(p.fieldEdge),
                primary = Color(p.primary), primaryInk = Color(p.primaryInk),
                ink = Color(p.ink), inkMuted = Color(p.inkMuted), inkFaint = Color(p.inkFaint),
                accent = Color(p.accent), accentHover = Color(p.accentHover), accentInk = Color(p.accentInk), accentSoft = Color(p.accentSoft),
                success = Color(p.success), warning = Color(p.warning), danger = Color(p.danger), focus = Color(p.focus),
                glow = p.glow.map(::Color),
                aurora = (if (night) Tokens.aurora else Tokens.auroraPaper).map(::Color),
            )
        }
    }
}

private val LocalDress = staticCompositionLocalOf { dress(null, Mode.Night) }
private val LocalColors = staticCompositionLocalOf { ThemeColors.of(Mode.Night) }
private val LocalLook = staticCompositionLocalOf { Look() }
private val LocalGlow = staticCompositionLocalOf<GlowArt?> { null }

/** The pages on the screen that wear a dress of their own, the last on top. */
private val LocalPages = staticCompositionLocalOf { mutableStateListOf<Dress>() }

object Theme {
    /** For where this is drawn: straight on the page, or on a card ([OnCard]). */
    val colors: ThemeColors @Composable @ReadOnlyComposable get() = LocalColors.current

    /** For a card's own fill and line, wherever it stands. */
    val card: ThemeColors @Composable @ReadOnlyComposable get() = LocalDress.current.card
    internal val dress: Dress @Composable @ReadOnlyComposable get() = LocalDress.current

    /** The covers every page is lit by. Null in the app's own look. */
    internal val glow: GlowArt? @Composable @ReadOnlyComposable get() = LocalGlow.current
    val look: Look @Composable @ReadOnlyComposable get() = LocalLook.current

    val serif = FontFamily(Font(R.font.fraunces_regular, FontWeight.Normal), Font(R.font.fraunces_semibold, FontWeight.SemiBold))

    val rounded = FontFamily(Font(R.font.nunito_semibold, FontWeight.SemiBold))

    /** Text straight under a heading, and everything without a style of its own. */
    val body = TextStyle(fontSize = 16.sp, lineHeight = 22.sp)
    val callout = TextStyle(fontSize = 15.sp, lineHeight = 20.sp)
    val footnote = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)

    /**
     * Headings. They grow with the phone's text size to one and a half times, and from there only
     * as far as it takes to stay bigger than the text under them (Theme.display on the iPhone).
     * They wear your theme's font. The wordmark keeps its own [font], and stops sooner ([most]):
     * past that, it would only crowd the page.
     */
    @Composable
    fun display(size: Int, most: Float = 1.5f, font: FontFamily = dress.headings): TextStyle = with(LocalDensity.current) {
        val capped = minOf(size.sp.toPx(), maxOf(size.dp.toPx() * most, if (most < 1.5f) 0f else body.fontSize.toPx() * OVER_BODY))
        TextStyle(fontFamily = font, fontWeight = FontWeight.SemiBold, fontSize = capped.toSp(), lineHeight = (capped * 1.18f).toSp())
    }

    /** Text so large that a page gives it the width of the screen, one thing under the other. */
    val largeText: Boolean @Composable @ReadOnlyComposable get() = LocalDensity.current.fontScale >= 1.5f

    private const val OVER_BODY = 1.15f
}

/**
 * Dresses everything in it in your look: Night, Paper or the phone's own, and [theme] over it.
 * [glow] is what [rememberGlow] made of your theme's books.
 */
@Composable
fun BookWormsTheme(look: Look = Look(), theme: PageTheme? = null, glow: GlowArt? = null, content: @Composable () -> Unit) = Dressed(look, theme, glow) {
    val pages = remember { mutableStateListOf<Dress>() }
    val light = (pages.lastOrNull() ?: Theme.dress).page.mode == Mode.Paper
    LocalActivity.current?.window?.let { SideEffect { it.barsOn(light) } }
    CompositionLocalProvider(LocalPages provides pages, content = content)
}

/** The page that's open wears [dress] instead, and the phone's bars go by it as long as it's there. Null leaves both as they are. */
@Composable
internal fun PageDress(dress: Dress?, glow: GlowArt?, content: @Composable () -> Unit) {
    val pages = LocalPages.current
    DisposableEffect(pages, dress) {
        if (dress != null) pages.add(dress)
        onDispose { if (dress != null) pages.remove(dress) }
    }
    // One place for what's in it, so that nothing starts over when the dress becomes known.
    Wearing(Theme.look, dress ?: Theme.dress, if (dress == null) Theme.glow else glow, content)
}

/** The phone's own bars in a color that shows on the page, which is [light] or not. */
internal fun Window.barsOn(light: Boolean) = WindowCompat.getInsetsController(this, decorView).run {
    isAppearanceLightStatusBars = light
    isAppearanceLightNavigationBars = light
}

/** Only what's in it, such as a sample of a look you're trying on. The window's own bars stay as they are. */
@Composable
fun Dressed(look: Look, theme: PageTheme?, glow: GlowArt? = null, content: @Composable () -> Unit) = Wearing(look, dressOf(look, theme), glow, content)

/** What [theme] makes of your look on this phone. */
@Composable
internal fun dressOf(look: Look, theme: PageTheme?): Dress {
    val mode = modeOf(look)
    val firm = wantsContrast()
    return remember(theme, mode, firm) { dress(theme, mode, firm) }
}

@Composable
private fun Wearing(look: Look, dress: Dress, glow: GlowArt?, content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = remember(dress) { dress.card.material() }) {
        CompositionLocalProvider(LocalDress provides dress, LocalLook provides look, LocalGlow provides glow, LocalTextStyle provides Theme.body) {
            On(dress.page, content)
        }
    }
}

/** Night or Paper, as the phone has it when you leave it to that. */
@Composable
fun modeOf(look: Look): Mode = when (look.theme) {
    "paper" -> Mode.Paper
    "system" -> if (isSystemInDarkTheme()) Mode.Night else Mode.Paper
    else -> Mode.Night
}

/** What's in it stands on a card, a sheet or a bar: Night or Paper, whatever color the page is. */
@Composable
fun OnCard(content: @Composable () -> Unit) = On(Theme.card, content)

@Composable
private fun On(colors: ThemeColors, content: @Composable () -> Unit) = CompositionLocalProvider(
    LocalColors provides colors,
    LocalContentColor provides colors.ink,
    LocalTextSelectionColors provides TextSelectionColors(handleColor = colors.accent, backgroundColor = colors.accent.copy(alpha = 0.3f)),
    content = content,
)

/** Whether the phone was asked for more contrast (Android 14 and later: Settings, Accessibility, Color and motion). */
@Composable
private fun wantsContrast(): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return false
    val context = LocalContext.current
    val phone = remember(context) { context.getSystemService(UiModeManager::class.java) }
    var contrast by remember(phone) { mutableFloatStateOf(phone.contrast) }
    DisposableEffect(phone) {
        val watch = UiModeManager.ContrastChangeListener { contrast = it }
        phone.addContrastChangeListener(context.mainExecutor, watch)
        onDispose { phone.removeContrastChangeListener(watch) }
    }
    return contrast >= 0.5f // Medium or High
}

/** For the parts Material draws itself: sheets, dialogs and touches. */
private fun ThemeColors.material() = (if (mode == Mode.Night) darkColorScheme() else lightColorScheme()).copy(
    primary = primary, onPrimary = primaryInk, secondary = accent, onSecondary = accentInk,
    background = bg, onBackground = ink, surface = surfaceRaised, onSurface = ink, onSurfaceVariant = inkMuted,
    surfaceContainerLow = surfaceRaised, surfaceContainer = surfaceRaised, surfaceContainerHigh = surfaceRaised,
    outline = fieldEdge, outlineVariant = line, error = danger,
)
