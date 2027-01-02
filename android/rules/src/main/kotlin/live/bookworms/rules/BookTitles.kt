package live.bookworms.rules

import java.text.Normalizer
import java.util.Locale

/** Titles as catalogs write them (src/domain/covers.ts). */
object BookTitles {
    private val fractions = mapOf("½" to "1/2", "¼" to "1/4", "¾" to "3/4", "⅓" to "1/3", "⅔" to "2/3", "⅛" to "1/8", "⅜" to "3/8", "⅝" to "5/8", "⅞" to "7/8")
    private val fraction = Regex("""\s*([½¼¾⅓⅔⅛⅜⅝⅞])\s*""")
    private val accents = Regex("[\\u0300-\\u036f]")
    private val between = Regex("""[^\p{L}\p{N}]+""")

    /** The same for one title however its accents, its case and its punctuation are written. */
    fun key(title: String): String =
        Normalizer.normalize(fraction.replace(title) { " ${fractions[it.groupValues[1]]} " }, Normalizer.Form.NFKD).replace(accents, "").lowercase(Locale.ROOT).replace(between, " ").trim()

    /** Whether the [book] isn't among what's [taken] in any edition, as another one of it is the same to look at. It is from then on. */
    internal fun fresh(book: SpaceBook, taken: MutableSet<String>): Boolean {
        val its = listOf(book.id, key(book.title))
        return its.none(taken::contains).also { if (it) taken += its }
    }
}
