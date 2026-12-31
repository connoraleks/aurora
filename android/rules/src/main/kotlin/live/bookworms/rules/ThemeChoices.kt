package live.bookworms.rules

/** One of a few to pick from. [key] is how the database has it. */
data class ThemeOption(val key: String, val label: String, val hint: String? = null)

/** A theme you can put on with one tap. It leaves your cards alone. */
data class ReadyTheme(val id: String, val label: String, val backdrop: String, val accent: String, val font: String)

/**
 * What there is to pick in Theme and colors, and its words (src/domain/app-theme.ts, profile-space.ts
 * and settings.ts, ThemeChoices.swift on the iPhone). The first of each list is what somebody has who never picked.
 */
object ThemeChoices {
    const val OWN = "custom"

    /** Night, Paper, or what the phone is set to. */
    val modes = listOf(ThemeOption("night", "Night"), ThemeOption("paper", "Paper"), ThemeOption("system", "Match device"))

    val glows = listOf(
        ThemeOption("cover", "Full", "A cover glows behind the page, with more books along the bottom: your theme book, or with the Book Worms theme the book you're reading."),
        ThemeOption("calm", "Calm", "Only the soft wash of that cover at the top. Nothing along the bottom, nothing moving."),
        ThemeOption("plain", "Off", "No covers behind the page, only your backdrop."),
    )

    val cards = listOf(
        ThemeOption("match", "See-through", "Your backdrop shows through your cards."),
        ThemeOption("plain", "Solid", "Dark cards on Night, light ones on Paper, whatever your backdrop is."),
        ThemeOption("accent", "Accent", "Your cards take your accent color, deep on Night and pale on Paper so text stays easy to read."),
        ThemeOption(OWN, "Custom", "Any color you like, deep on Night and pale on Paper so text stays easy to read."),
    )

    val fonts = listOf(ThemeOption("serif", "Classic"), ThemeOption("sans", "Clean"), ThemeOption("rounded", "Rounded"), ThemeOption("mono", "Typewriter"))

    /** One for each backdrop there is. */
    val ready = listOf(
        ReadyTheme("default", "Book Worms", "glow", "cream", "serif"),
        ReadyTheme("cover", "Book cover", "cover", "cream", "serif"),
        ReadyTheme("library", "Old library", "library", "amber", "serif"),
        ReadyTheme("rain", "Rainy window", "rain", "sky", "sans"),
        ReadyTheme("night", "Night sky", "night", "lilac", "serif"),
        ReadyTheme("meadow", "Meadow", "meadow", "sage", "rounded"),
        ReadyTheme("sunset", "Sunset", "sunset", "rose", "serif"),
    )

    /** Your own colors before you've picked any. */
    const val CUSTOM_ACCENT = "#5b8def"
    const val CUSTOM_BACKDROP = "#2f6f73"
    const val CUSTOM_CARD = "#6b4a7a"

    const val NOTE_MAX = 140
    const val GLOW_HINT = "Only you see it."
    const val BOOK_HINT = "One book that sums you up, shown big near the top of your page, with a line about it. Its cover glows behind your page and app with any theme but Book Worms."

    /** The one that's on, or null for a mix of your own. Cards are picked apart from them, so they don't count. */
    fun ready(theme: PageTheme): ReadyTheme? = ready.find { it.backdrop == theme.backdrop && it.accent == theme.accent && it.font == theme.font }

    /** "Night, Old library". [theme] is null for the app's own look, which is "Night" alone. */
    fun name(mode: String, theme: PageTheme?): String =
        listOfNotNull((modes.find { it.key == mode } ?: modes.first()).label, theme?.let { ready(it)?.label ?: "Your own" }).joinToString(", ")

    /** With any backdrop but the app's own: whose cover glows, and where. */
    fun glowLine(title: String?, appWide: Boolean): String {
        val glows = if (appWide) "and app glow" else "glows"
        return if (!title.isNullOrEmpty()) "Your page $glows with the colors of $title." else "Pick a theme book or a Top 8 book and your page $glows with its cover."
    }

    fun backdropNote(theme: PageTheme): String =
        if (theme.backdrop == OWN) "Your own color fills the page, exactly as you picked it. Night or Paper changes the cards." else now(ready.first { it.backdrop == theme.backdrop }.label)

    /** Says so when the color you picked had to move, so that it can be read. */
    fun accentNote(theme: PageTheme): String {
        if (theme.accent != OWN) return now(theme.accent.replaceFirstChar { it.uppercaseChar() })
        val picked = theme.accentColor
        val shown = AppTheme.resolveAccent(theme)
        val cards = if (shown?.page == null) "" else " cards"
        val moved = if (shown == null) emptyList() else listOfNotNull(
            "lighter on Night$cards".takeIf { shown.night != picked },
            "darker on Paper$cards".takeIf { shown.paper != picked },
            shown.page?.takeIf { it != picked }?.let { "${if (AppTheme.textMode(theme.backdropColor!!) == Mode.Night) "lighter" else "darker"} on the page" },
        )
        if (moved.isEmpty()) return "The color of buttons, links and little touches."
        return "We made your color a little ${Words.listed(moved)} so buttons and links stay easy to read. The hue stays yours."
    }

    private fun now(label: String) = "Now: $label, from the ready-made themes. Pick a color to use your own."

    /** One line, no longer than [most]. */
    fun cleanLine(text: String, most: Int): String = Words.oneLine(text).take(most)
}
