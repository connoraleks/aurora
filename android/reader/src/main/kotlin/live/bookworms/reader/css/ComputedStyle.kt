package live.bookworms.reader.css

enum class Align { START, CENTER, END, JUSTIFY }
enum class Display { BLOCK, INLINE, LIST_ITEM, NONE, TABLE, TABLE_ROW, TABLE_CELL }
enum class ListStyle { NONE, DISC, CIRCLE, SQUARE, DECIMAL, LOWER_ALPHA, UPPER_ALPHA, LOWER_ROMAN, UPPER_ROMAN }
enum class Vertical { BASELINE, SUP, SUB }
enum class LetterCase { NONE, UPPERCASE, LOWERCASE, CAPITALIZE }

/** What an element looks like once every rule has had its say. Sizes are in points. */
data class ComputedStyle(
    val fontFamilies: List<String> = listOf("serif"),
    val fontSize: Double = 16.0,
    val fontWeight: Int = 400,
    val italic: Boolean = false,
    val smallCaps: Boolean = false,
    /** Times the font's size. Null is "normal". */
    val lineHeight: Double? = null,
    val textAlign: Align = Align.START,
    val textIndent: Double = 0.0,
    val marginTop: Double = 0.0,
    val marginBottom: Double = 0.0,
    val marginLeft: Double = 0.0,
    val marginRight: Double = 0.0,
    val paddingLeft: Double = 0.0,
    val paddingRight: Double = 0.0,
    val paddingTop: Double = 0.0,
    val paddingBottom: Double = 0.0,
    val minHeight: Double = 0.0,
    val letterSpacing: Double = 0.0,
    val letterCase: LetterCase = LetterCase.NONE,
    val underline: Boolean = false,
    val strikethrough: Boolean = false,
    val color: Rgba? = null,
    val backgroundColor: Rgba? = null,
    val display: Display = Display.BLOCK,
    val listStyle: ListStyle = ListStyle.NONE,
    val breakBefore: Boolean = false,
    val breakAfter: Boolean = false,
    val vertical: Vertical = Vertical.BASELINE,
    val width: Length? = null,
    val height: Length? = null,
    val preservesWhitespace: Boolean = false,
) {
    /** What a child starts from: what is inherited stays, the rest is as new. */
    fun inherited() = ROOT.copy(
        fontFamilies = fontFamilies, fontSize = fontSize, fontWeight = fontWeight, italic = italic, smallCaps = smallCaps, lineHeight = lineHeight,
        textAlign = textAlign, textIndent = textIndent, letterSpacing = letterSpacing, letterCase = letterCase, underline = underline,
        strikethrough = strikethrough, color = color, listStyle = listStyle, preservesWhitespace = preservesWhitespace, display = Display.INLINE,
    )

    companion object {
        val ROOT = ComputedStyle()
    }
}
