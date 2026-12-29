package live.bookworms.rules

import java.text.Normalizer

/**
 * How titles and names stand in a list: the website's `localeCompare`, for what they hold.
 * Android's own answer differs from the one the tests get, so the order is written out here.
 */
object Sorting {
    /** Marks in the order they stand, all of them before digits and letters. */
    private const val MARKS = " _-–—,;:!¡?¿.…'‘’\"“”()[]{}@*/\\&#%`^+<=>|~$"
    private val ARTICLE = Regex("""^(the|a|an)\s+""", RegexOption.IGNORE_CASE)
    private val WHOLE = mapOf('ß' to "ss", 'æ' to "ae", 'Æ' to "AE", 'œ' to "oe", 'Œ' to "OE", 'ø' to "o\u0338", 'Ø' to "O\u0338", 'ł' to "l\u0335", 'Ł' to "L\u0335")

    /** A text ready to be compared: its letters first, then their accents, then small before capital. */
    class Key(text: String) : Comparable<Key> {
        private val letters: String
        private val accents: String
        private val capitals: String

        init {
            val letters = StringBuilder()
            val accents = StringBuilder()
            val capitals = StringBuilder()
            val plain = if (text.any { it in WHOLE }) buildString { text.forEach { append(WHOLE[it] ?: it) } } else text
            for (char in Normalizer.normalize(plain, Normalizer.Form.NFD)) {
                if (Character.getType(char) == Character.NON_SPACING_MARK.toInt()) {
                    if (accents.isNotEmpty()) accents[accents.length - 1] = char
                    continue
                }
                letters.append(place(char))
                accents.append(' ')
                capitals.append(if (char.isUpperCase()) '1' else '0')
            }
            this.letters = letters.toString()
            this.accents = accents.toString()
            this.capitals = capitals.toString()
        }

        private fun place(char: Char): Char {
            val mark = if (char.isWhitespace()) 0 else MARKS.indexOf(char)
            return if (mark >= 0) (mark + 1).toChar() else char.lowercaseChar()
        }

        override fun compareTo(other: Key): Int = compareValuesBy(this, other, { it.letters }, { it.accents }, { it.capitals })
    }

    fun compare(a: String, b: String): Int = Key(a).compareTo(Key(b))

    fun withoutArticle(title: String): String = title.replace(ARTICLE, "")

    /** "The Hobbit" stands under H. */
    fun titleKey(title: String): String = withoutArticle(title).lowercase()
}

/** Sorted by [order], and what's equal there by [text]. Each text is made ready once. */
internal fun <T> List<T>.sortedByText(order: Comparator<T> = Comparator { _, _ -> 0 }, text: (T) -> String): List<T> =
    map { it to Sorting.Key(text(it)) }
        .sortedWith { a, b -> order.compare(a.first, b.first).takeIf { it != 0 } ?: a.second.compareTo(b.second) }
        .map { it.first }
