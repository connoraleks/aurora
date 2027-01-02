package live.bookworms.reader.css

/** A number as CSS writes one. Kotlin alone would also take "1f" and "NaN". */
internal fun String.cssNumber(): Double? = if (NUMBER.matches(this)) toDoubleOrNull()?.coerceIn(-MOST, MOST) else null

/** Longer than any page, and short enough to reckon with. */
private const val MOST = 100_000.0
private val NUMBER = Regex("[+-]?([0-9]+\\.?[0-9]*|\\.[0-9]+)(e[+-]?[0-9]+)?", RegexOption.IGNORE_CASE)

/** A CSS length. A pixel is a point, and a point a dp: what a phone's own text is measured in. */
data class Length(val value: Double, val unit: Unit) {
    enum class Unit(val sign: String) { PX("px"), PT("pt"), EM("em"), REM("rem"), PERCENT("%"), ZERO("") }

    /** In points. [percentOf] is what 100 % means, else the font's size. */
    fun points(fontSize: Double, rootFontSize: Double = 16.0, percentOf: Double? = null): Double = when (unit) {
        Unit.PX, Unit.PT -> value
        Unit.EM -> value * fontSize
        Unit.REM -> value * rootFontSize
        Unit.PERCENT -> value / 100 * (percentOf ?: fontSize)
        Unit.ZERO -> 0.0
    }

    companion object {
        val ZERO = Length(0.0, Unit.ZERO)
        private val pattern = Regex("([+-]?(?:[0-9]+\\.?[0-9]*|\\.[0-9]+))(px|pt|em|rem|%|ex|ch|pc|in|cm|mm)?")

        fun parse(text: String): Length? {
            val (number, unit) = pattern.matchEntire(text.trim().lowercase())?.destructured ?: return null
            val value = number.toDouble().coerceIn(-MOST, MOST)
            if (value == 0.0) return ZERO
            return when (unit) {
                "px", "" -> Length(value, Unit.PX)
                "pt" -> Length(value, Unit.PT)
                "em" -> Length(value, Unit.EM)
                "rem" -> Length(value, Unit.REM)
                "%" -> Length(value, Unit.PERCENT)
                "ex", "ch" -> Length(value / 2, Unit.EM)
                "pc" -> Length(value * 12, Unit.PT)
                "in" -> Length(value * 72, Unit.PT)
                "cm" -> Length(value * 72 / 2.54, Unit.PT)
                else -> Length(value * 72 / 25.4, Unit.PT)
            }
        }
    }
}
