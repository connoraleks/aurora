package live.bookworms.reader.page

import live.bookworms.reader.css.Rgba

/** How a reader wants a book set. */
data class TextStyle(
    val mode: Mode = Mode.BOOK,
    /** The typeface in [Mode.OWN]. Null is the phone's serif. */
    val fontFamily: String? = null,
    /** Every size times this, 0.7 to 2.5. */
    val sizeScale: Double = 1.0,
    /** Times a typeface's natural line, in [Mode.OWN] and where a book says nothing. */
    val lineHeight: Double = 1.15,
    /** Times the usual page margin. */
    val margins: Double = 1.0,
    val justified: Boolean = false,
    val hyphenate: Boolean = true,
    val bold: Boolean = false,
    /** The size of plain text in [Mode.OWN], in points. */
    val baseSize: Double = 17.0,
) {
    enum class Mode {
        /** As the book was made: its typefaces, sizes and spacing. */
        BOOK,

        /** As the reader chose, keeping only how the book is built up. */
        OWN,
    }
}

/** A page's colors. */
data class PageTheme(val text: Rgba, val background: Rgba, val link: Rgba, val isDark: Boolean) {
    /** The color of words the book gave [color]. Almost black or almost white means the book took its page for white: the page's own, then. */
    internal fun words(color: Rgba?): Rgba {
        if (color == null || color.a <= 0.1) return text
        val isGray = maxOf(color.r, color.g, color.b) - minOf(color.r, color.g, color.b) < 0.12
        return if (isGray && (color.luminance < 0.25 || color.luminance > 0.85)) text else color.mixed(text, 0.3)
    }

    companion object {
        val PAPER = PageTheme(Rgba(0x1A1A1A), Rgba(0xFFFFFF), Rgba(0x1F5FBF), false)
        val SEPIA = PageTheme(Rgba(0x5B4636), Rgba(0xFAF4E8), Rgba(0x7A4A1A), false)
        val NIGHT = PageTheme(Rgba(0xE6E6E6), Rgba(0x000000), Rgba(0x8AB4F8), true)
    }
}
