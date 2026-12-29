package live.bookworms.app.design

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.text.font.FontFamily
import live.bookworms.rules.AppTheme
import live.bookworms.rules.Mode
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Tokens
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DressTest {
    private val rain = PageTheme(backdrop = "rain", accent = "sky")
    private val gray = PageTheme(backdrop = "custom", backdropColor = "#808080")

    private fun assertColor(expected: Color, actual: Color) {
        assertEquals(expected.red, actual.red, 0.006f)
        assertEquals(expected.green, actual.green, 0.006f)
        assertEquals(expected.blue, actual.blue, 0.006f)
        assertEquals(expected.alpha, actual.alpha, 0.006f)
    }

    @Test fun `the app's own look is the website's colors`() {
        for (mode in Mode.entries) {
            val dress = dress(null, mode)
            assertEquals(ThemeColors.of(mode), dress.page)
            assertEquals(dress.page, dress.card)
            assertNull(dress.wash)
        }
    }

    @Test fun `more contrast firms lines, edges and the quieter text`() {
        for ((mode, firm) in listOf(Mode.Night to Tokens.highContrastNight, Mode.Paper to Tokens.highContrastPaper)) {
            val expected = ThemeColors.of(mode).copy(
                line = Color(firm.line), lineStrong = Color(firm.lineStrong), fieldEdge = Color(firm.fieldEdge),
                inkMuted = Color(firm.inkMuted), inkFaint = Color(firm.inkFaint),
            )
            assertEquals(expected, dress(null, mode, firm = true).page)
        }
    }

    @Test fun `a ready-made theme fills the page and firms the text on it`() {
        val dress = dress(rain, Mode.Night)
        assertEquals(AppTheme.pageColors(rain, Mode.Night)!!.map { color(it) }, dress.wash)
        assertEquals(color(AppTheme.pagePlain(rain, Mode.Night).bg), dress.page.bg)
        assertEquals(color(AppTheme.pagePlain(rain, Mode.Night).raised), dress.page.surfaceRaised)
        assertEquals(Color(Tokens.washedNight.inkMuted), dress.page.inkMuted)
        assertEquals(Color(Tokens.washedNight.danger), dress.card.danger)
        assertEquals(dress.page, dress.card)
    }

    @Test fun `buttons, links and progress take the theme's accent`() {
        for (mode in Mode.entries) {
            val accent = AppTheme.resolveAccent(rain)!!.let { color(if (mode == Mode.Night) it.night else it.paper) }
            val colors = dress(rain, mode).page
            assertEquals(listOf(accent, accent), listOf(colors.primary, colors.accent))
            assertEquals(colors.accentInk, colors.primaryInk)
            assertEquals(listOf(accent, accent, colors.accentHover), colors.aurora)
            assertNotEquals(accent, colors.accentHover)
        }
    }

    @Test fun `over a color you picked, the page and its cards have text of their own`() {
        // Black reads better than white on this gray, also at Night, whose cards stay dark.
        val dress = dress(gray, Mode.Night)
        assertEquals(Mode.Paper, dress.page.mode)
        assertEquals(Mode.Night, dress.card.mode)
        assertEquals(color("#808080"), dress.page.bg)
        assertEquals(color("#000000"), dress.page.ink)
        assertEquals(Color(Tokens.night.ink), dress.card.ink)
        assertEquals(color(AppTheme.resolveAccent(gray)!!.page!!), dress.page.accent)
        assertEquals(color(AppTheme.resolveAccent(gray)!!.night), dress.card.accent)
    }

    @Test fun `see-through cards let that color through, and come out as strong as text allows`() {
        for (mode in Mode.entries) {
            val card = dress(gray, mode).card.surface
            assertColor(color(AppTheme.cardFill(gray, mode)!!), card.compositeOver(color("#808080")))
            assertNotEquals(1f, card.alpha)
        }
    }

    @Test fun `cards in a color of their own are filled with it`() {
        val theme = PageTheme(cards = "custom", cardColor = "#3366aa")
        val dress = dress(theme, Mode.Night)
        assertEquals(color(AppTheme.cardFill(theme, Mode.Night)!!), dress.card.surface)
        assertNull(dress.wash)
        assertEquals(Color(Tokens.night.bg), dress.page.bg)
    }

    @Test fun `headings follow the theme's font`() {
        val fonts = listOf("serif", "sans", "rounded", "mono").map { dress(PageTheme(font = it), Mode.Night).headings }
        assertEquals(listOf(Theme.serif, FontFamily.Default, Theme.rounded, FontFamily.Monospace), fonts)
    }
}
