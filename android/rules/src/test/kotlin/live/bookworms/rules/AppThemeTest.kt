package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AppThemeTest {
    @Serializable
    data class Stored(
        val backdrop: String? = null,
        val accent: String? = null,
        val font: String? = null,
        val accentColor: String? = null,
        val backdropColor: String? = null,
        val cards: String? = null,
        val cardColor: String? = null,
    ) {
        fun parsed() = PageTheme.parse(backdrop, accent, font, accentColor, backdropColor, cards, cardColor)
    }

    @Test
    fun `reads a saved theme as the website does`() = replay<Stored, Stored>("page-theme") {
        it.parsed().run { Stored(backdrop, accent, font, accentColor, backdropColor, cards, cardColor) }
    }

    @Serializable
    data class Tones(
        val ink: String, val muted: Double, val faint: Double, val edge: Double, val sunken: Double, val soft: Double,
        val success: String, val warning: String, val danger: String, val focus: String, val ring: String,
    )

    @Serializable
    data class Haze(val color: String, val alpha: Double)

    @Serializable
    data class Shelf(val back: String, val color: String, val haze: Haze?)

    @Serializable
    data class InMode(val page: List<String>?, val bg: String, val raised: String, val card: String?, val text: Tones?, val soft: String, val shelf: Shelf)

    @Serializable
    data class Accent(val night: String, val paper: String, val page: String?)

    @Serializable
    data class Colors(
        val customized: Boolean, val washed: Boolean, val textMode: String?, val accent: Accent?,
        val night: InMode, val paper: InMode, val onPage: Tones?,
    )

    private fun tones(theme: PageTheme, place: Place) =
        AppTheme.textTones(theme, place)?.run { Tones(ink, muted, faint, edge, sunken, soft, success, warning, danger, focus, ring) }

    private fun inMode(theme: PageTheme, mode: Mode, place: Place): InMode {
        val plain = AppTheme.pagePlain(theme, mode)
        return InMode(
            AppTheme.pageColors(theme, mode), plain.bg, plain.raised, AppTheme.cardFill(theme, mode), tones(theme, place),
            AppTheme.softOn(plain.raised, "#5b8def", mode),
            Shelf(AppTheme.shelfBack(theme, mode), AppTheme.shelfColor(theme, mode), AppTheme.shelfHaze(theme, mode)?.run { Haze(color, alpha) }),
        )
    }

    @Test
    fun `colors the app as the website does in every theme`() = replay<Stored, Colors>("app-theme") { stored ->
        val theme = stored.parsed()
        Colors(
            customized = AppTheme.isCustomized(theme),
            washed = AppTheme.isWashed(theme),
            textMode = theme.backdropColor?.let { AppTheme.textMode(it).name.lowercase() },
            accent = AppTheme.resolveAccent(theme)?.run { Accent(night, paper, page) },
            night = inMode(theme, Mode.Night, Place.Night),
            paper = inMode(theme, Mode.Paper, Place.Paper),
            onPage = tones(theme, Place.Page),
        )
    }

    @Test
    fun `reads only colors written with six digits`() {
        assertEquals(Rgb(244.0, 239.0, 228.0), ColorMath.parseHex("#F4efe4"))
        assertNull(ColorMath.parseHex("f4efe4"))
        assertNull(ColorMath.parseHex("#fff"))
    }
}
