package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class ThemeChoicesTest {
    @Serializable
    data class Option(val key: String, val label: String, val hint: String?)

    @Test fun `there's as much to pick as on the website`() = replay<String, List<Option>>("theme-choices") { list ->
        val all = when (list) {
            "modes" -> ThemeChoices.modes
            "glows" -> ThemeChoices.glows
            "cards" -> ThemeChoices.cards
            else -> ThemeChoices.fonts
        }
        all.map { Option(it.key, it.label, it.hint) }
    }

    @Serializable
    data class Ready(val id: String, val label: String, val backdrop: String, val accent: String, val font: String)

    @Test fun `the ready-made themes`() = replay<String, List<Ready>>("theme-ready") {
        ThemeChoices.ready.map { Ready(it.id, it.label, it.backdrop, it.accent, it.font) }
    }

    @Serializable
    data class Usual(val theme: String, val style: String, val intensity: Int)

    @Serializable
    data class Said(val accent: String, val backdrop: String, val card: String, val noteMax: Int, val bookHint: String, val glowHint: String, val look: Usual)

    @Test fun `where colors start, and what's said`() = replay<String, Said>("theme-words") {
        Said(
            ThemeChoices.CUSTOM_ACCENT, ThemeChoices.CUSTOM_BACKDROP, ThemeChoices.CUSTOM_CARD, ThemeChoices.NOTE_MAX, ThemeChoices.BOOK_HINT, ThemeChoices.GLOW_HINT,
            Usual(ThemeChoices.modes.first().key, ThemeChoices.glows.first().key, 100),
        )
    }

    @Serializable
    data class Wearing(val mode: String, val theme: AppThemeTest.Stored?)

    @Serializable
    data class Named(val name: String, val ready: String?)

    @Test fun `what the app wears has a name`() = replay<Wearing, Named>("theme-name") {
        val theme = it.theme?.parsed()
        Named(ThemeChoices.name(it.mode, theme), theme?.let(ThemeChoices::ready)?.id)
    }

    @Serializable
    data class Lit(val title: String?, val appWide: Boolean)

    @Test fun `whose cover glows, and where`() = replay<Lit, String>("theme-glow-line") { ThemeChoices.glowLine(it.title, it.appWide) }

    @Test fun `a note is one line, and no longer than fits`() = replay<String, String>("clean-line") { ThemeChoices.cleanLine(it, ThemeChoices.NOTE_MAX) }

    @Serializable
    data class Pair(val night: String, val paper: String)

    @Serializable
    data class Swatches(val accents: Map<String, Pair>? = null, val backdrops: Map<String, List<String>>? = null, val own: List<String>? = null)

    @Test fun `a swatch has the theme's own colors`() = replay<String, Swatches>("theme-swatches") { of ->
        when (of) {
            "accents" -> Swatches(accents = listOf("cream", "rose", "amber", "sage", "sky", "lilac").associateWith { PageTheme(accent = it).run { Pair(AppTheme.accentTone(this, Mode.Night), AppTheme.accentTone(this, Mode.Paper)) } })
            "backdrops" -> Swatches(backdrops = ThemeChoices.ready.mapNotNull { ready -> AppTheme.stops(PageTheme(backdrop = ready.backdrop))?.let { ready.backdrop to it } }.toMap())
            else -> Swatches(own = AppTheme.ownStops(of))
        }
    }

    // The website says these on its own page (page-editor.tsx), so there's nothing to ask it.

    @Test fun `what's said of the backdrop`() {
        assertEquals("Now: Meadow, from the ready-made themes. Pick a color to use your own.", ThemeChoices.backdropNote(PageTheme(backdrop = "meadow")))
        assertEquals("Now: Book Worms, from the ready-made themes. Pick a color to use your own.", ThemeChoices.backdropNote(PageTheme()))
        assertEquals("Your own color fills the page, exactly as you picked it. Night or Paper changes the cards.", ThemeChoices.backdropNote(PageTheme(backdrop = "custom", backdropColor = "#2f6f73")))
    }

    @Test fun `an accent that had to move says how`() {
        fun note(accent: String, backdrop: String? = null) = ThemeChoices.accentNote(PageTheme(accent = "custom", accentColor = accent, backdrop = if (backdrop == null) "glow" else "custom", backdropColor = backdrop))
        assertEquals("Now: Sage, from the ready-made themes. Pick a color to use your own.", ThemeChoices.accentNote(PageTheme(accent = "sage")))
        assertEquals("We made your color a little lighter on Night so buttons and links stay easy to read. The hue stays yours.", note("#10204a"))
        assertEquals("We made your color a little darker on Paper so buttons and links stay easy to read. The hue stays yours.", note("#f6e27a"))
        assertEquals("We made your color a little lighter on Night cards, darker on Paper cards and lighter on the page so buttons and links stay easy to read. The hue stays yours.", note("#7a7a7a", "#2f4f73"))
        assertEquals("We made your color a little darker on Paper cards and darker on the page so buttons and links stay easy to read. The hue stays yours.", note("#f0d060", "#f4f0e0"))
    }

    @Test fun `one that reads everywhere is as you picked it`() {
        val fits = (0..255).firstNotNullOfOrNull { v ->
            val gray = "#%02x%02x%02x".format(v, v, v)
            PageTheme(accent = "custom", accentColor = gray).takeIf { AppTheme.resolveAccent(it).let { r -> r?.night == gray && r.paper == gray } }
        }
        // No color reads on both, so the words are for a page of your own at most.
        assertEquals(null, fits)
    }
}
