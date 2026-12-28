package live.bookworms.rules

import org.junit.Assert.assertTrue
import org.junit.Test

/** WCAG 2.1 AA on the colors Android draws with: text 4.5:1, a field's edge 3:1, on everything they sit on. */
class ContrastTest {
    private fun rgb(color: Long) = Rgb((color shr 16 and 255).toDouble(), (color shr 8 and 255).toDouble(), (color and 255).toDouble())

    private fun over(color: Long, under: Rgb): Rgb = ColorMath.mix(under, rgb(color), (color shr 24 and 255) / 255.0)

    private fun check(what: String, color: Long, surfaces: Map<String, Rgb>, least: Double) {
        for ((where, surface) in surfaces) {
            val ratio = ColorMath.contrast(over(color, surface), surface)
            assertTrue("$what on $where is %.2f to 1, and needs %.1f".format(ratio, least), ratio >= least)
        }
    }

    private fun surfaces(p: Palette): Map<String, Rgb> {
        val page = rgb(p.bg)
        return mapOf(
            "the page" to page,
            "a card" to over(p.surface, page),
            "a menu" to rgb(p.surfaceRaised),
            "a chip on the page" to over(p.surfaceSunken, page),
            "a chip on a menu" to over(p.surfaceSunken, rgb(p.surfaceRaised)),
        )
    }

    private val modes = listOf(
        Triple("Night", Tokens.night, Tokens.highContrastNight),
        Triple("Paper", Tokens.paper, Tokens.highContrastPaper),
    )

    @Test
    fun `text can be read on every surface`() {
        for ((mode, p, more) in modes) {
            val text = mapOf(
                "ink" to p.ink, "muted" to p.inkMuted, "faint" to p.inkFaint, "accent" to p.accent, "success" to p.success,
                "warning" to p.warning, "danger" to p.danger, "muted with more contrast" to more.inkMuted, "faint with more contrast" to more.inkFaint,
            )
            for ((name, color) in text) check("$mode $name", color, surfaces(p), 4.5)
            check("$mode button text", p.primaryInk, mapOf("a button" to rgb(p.primary)), 4.5)
            check("$mode accent button text", p.accentInk, mapOf("an accent button" to rgb(p.accent)), 4.5)
        }
    }

    @Test
    fun `a field's edge can be found`() {
        for ((mode, p, more) in modes) {
            val outside = surfaces(p).filterKeys { "chip" !in it }
            check("$mode edge", p.fieldEdge, outside, 3.0)
            check("$mode edge with more contrast", more.fieldEdge, outside, 3.0)
        }
    }

    @Test
    fun `text can be read on every ready-made theme's page`() {
        for (backdrop in listOf("library", "rain", "night", "meadow", "sunset")) {
            val theme = PageTheme.parse(backdrop, "cream", "serif", null, null, "match", null)
            for ((mode, washed, own) in listOf(
                Triple(Mode.Night, Tokens.washedNight, Tokens.night),
                Triple(Mode.Paper, Tokens.washedPaper, Tokens.paper),
            )) {
                val pages = checkNotNull(AppTheme.pageColors(theme, mode)).withIndex().associate { (at, color) ->
                    "$backdrop's color ${at + 1}" to checkNotNull(ColorMath.parseHex(color))
                }
                for ((name, color) in mapOf(
                    "ink" to own.ink, "muted" to washed.inkMuted, "faint" to washed.inkFaint, "success" to washed.success,
                    "warning" to washed.warning, "danger" to washed.danger,
                )) check("$mode $name", color, pages, 4.5)
                check("$mode edge", washed.fieldEdge, pages, 3.0)
            }
        }
    }
}
