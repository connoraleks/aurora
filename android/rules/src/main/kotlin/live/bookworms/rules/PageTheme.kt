package live.bookworms.rules

import java.util.Locale
import kotlinx.serialization.Serializable

/** The theme somebody picked (PageTheme in src/domain/profile-space.ts). Colors are "#rrggbb". */
@Serializable
data class PageTheme(
    val backdrop: String = "glow",
    val accent: String = "cream",
    val font: String = "serif",
    /** Only when [accent] is "custom". */
    val accentColor: String? = null,
    /** Only when [backdrop] is "custom". */
    val backdropColor: String? = null,
    val cards: String = "match",
    /** Only when [cards] is "custom". */
    val cardColor: String? = null,
) {
    companion object {
        private val backdrops = listOf("glow", "cover", "library", "rain", "night", "meadow", "sunset")
        private val accents = listOf("cream", "rose", "amber", "sage", "sky", "lilac")
        private val fonts = listOf("serif", "sans", "rounded", "mono")
        private val cardStyles = listOf("match", "plain", "accent", "custom")
        private val color = Regex("#?([0-9a-f]{6})")

        private fun hex(value: String?): String? =
            value?.trim()?.lowercase(Locale.ROOT)?.let(color::matchEntire)?.let { "#${it.groupValues[1]}" }

        private fun pick(from: List<String>, value: String?): String = value?.takeIf { it in from } ?: from.first()

        /**
         * A theme from what the database holds. A word this version doesn't know, or Custom
         * without a color, falls back to the app's own look, so nothing odd reaches the screen.
         */
        fun parse(
            backdrop: String?,
            accent: String?,
            font: String?,
            accentColor: String?,
            backdropColor: String?,
            cards: String?,
            cardColor: String?,
        ): PageTheme {
            val ownBackdrop = if (backdrop == "custom") hex(backdropColor) else null
            val ownAccent = if (accent == "custom") hex(accentColor) else null
            val ownCards = if (cards == "custom") hex(cardColor) else null
            return PageTheme(
                backdrop = if (ownBackdrop != null) "custom" else pick(backdrops, backdrop),
                accent = if (ownAccent != null) "custom" else pick(accents, accent),
                font = pick(fonts, font),
                accentColor = ownAccent,
                backdropColor = ownBackdrop,
                cards = if (cards == "custom" && ownCards == null) "match" else pick(cardStyles, cards),
                cardColor = ownCards,
            )
        }
    }
}
