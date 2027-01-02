package live.bookworms.reader.page

/** Reads the numbers and letters SVG packs together: "M0 30h144v3H0z", "1.5.5", "-1-2", "1e-3". */
internal class SvgNumbers(private val text: String) {
    private var at = 0

    private fun skip() { while (at < text.length && text[at] in " \t\n\r\u000C,") at++ }
    val atEnd: Boolean get() { skip(); return at >= text.length }

    /** The next step of a path, if a letter comes next. */
    fun command(): Char? {
        skip()
        return text.getOrNull(at)?.takeIf { it in "MmLlHhVvCcSsQqTtAaZz" }?.also { at++ }
    }

    /** A single 0 or 1, which may run into the next number. */
    fun flag(): Boolean? {
        skip()
        return text.getOrNull(at)?.takeIf { it == '0' || it == '1' }?.let { at++; it == '1' }
    }

    fun number(): Float? {
        skip()
        val found = NUMBER.matchAt(text, at)?.value ?: return null
        at += found.length
        return found.toFloat().takeIf { it.isFinite() }
    }

    /** This many, or null when there are fewer. */
    fun numbers(count: Int): FloatArray? = FloatArray(count) { number() ?: return null }

    companion object {
        private val NUMBER = Regex("[+-]?([0-9]+\\.?[0-9]*|\\.[0-9]+)([eE][+-]?[0-9]+)?")
        fun all(text: String): List<Float> = SvgNumbers(text).let { generateSequence(it::number).toList() }
    }
}
