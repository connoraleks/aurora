package live.bookworms.rules

import kotlin.math.ceil
import kotlinx.serialization.Serializable

/** Where in its book a quote is: how far in, and what the place is called ("Chapter 12", "p. 214"). */
@Serializable
data class QuotePlace(val percent: Double? = null, val label: String? = null)

/** A passage you saved from a book: tidying it, placing it, and the words around it (src/domain/quotes.ts). */
object Quotes {
    /** Long enough for a paragraph, short enough that quotes never add up to the book. */
    const val MAX = 1000
    const val NOTE_MAX = 500
    const val LABEL_MAX = 200

    /** After the name of who saved it, instead of the passage. */
    const val COVERED = "saved a quote. You haven't started this book."

    /** The same on somebody's page, under the book's name. */
    const val COVERED_ON_PAGE = "A quote from a book you haven't started."

    private const val OPENING = "\"“„«‘'"
    private const val CLOSING = "\"”»’'"
    private val UNSEEN = Regex("[\\u00AD\\u200B\\uFFFC]")

    /** What JavaScript counts as space. */
    private val SPACE = Regex("[\\s\\u000B\\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF]+")

    /** Without marks around the whole of it (they're added again where it shows), with each paragraph on a line. */
    fun clean(raw: String): String {
        val text = raw.replace(UNSEEN, "").split('\n').map { it.replace(SPACE, " ").trim() }.filter { it.isNotEmpty() }.joinToString("\n")
        if (text.length < 2 || text.first() !in OPENING || text.last() !in CLOSING) return text
        val inner = text.substring(1, text.length - 1)
        // Marks inside are somebody speaking, and then the outer ones may be too.
        return if (inner.any { it in OPENING || it in CLOSING }) text else inner.trim()
    }

    /** As the database counts it. */
    fun length(text: String): Int = text.codePointCount(0, text.length)

    /**
     * A page wins when the book's length is known, then a percent. A chapter alone is that chapter's
     * end, so nobody still in it is shown the quote early; beside the others it only names the place.
     */
    fun place(percent: Double?, page: Int?, totalPages: Int?, chapter: Chapter?): QuotePlace {
        val typed = page?.takeIf { it > 0 }
        val named = chapter?.title ?: typed?.let { "p. $it" }
        return when {
            typed != null && totalPages != null && totalPages > 0 -> QuotePlace(Percent.clamp(minOf(typed, totalPages).toDouble() / totalPages * 100), named)
            percent != null && percent.isFinite() -> QuotePlace(Percent.clamp(percent), named)
            chapter != null -> QuotePlace(Percent.reach(chapter.endPercent).toDouble(), named)
            else -> QuotePlace(null, named)
        }
    }

    /** "Chapter 12 · 34%", "p. 214", "34%", or nothing. */
    fun placeText(percent: Double?, label: String?): String? {
        val at = percent?.let { if (it <= 0) "Start" else if (it >= 100) "The end" else Percent.text(it) }
        return listOfNotNull(label?.trim()?.ifEmpty { null }, at).joinToString(" · ").ifEmpty { null }
    }

    fun locked(count: Int, next: Double?): String? {
        if (count <= 0) return null
        val what = if (count == 1) "1 quote" else "$count quotes"
        val where = next?.let { ", the next at ${Percent.reach(it)}%" }.orEmpty()
        return "$what from further on$where. Keep reading to unlock ${if (count == 1) "it" else "them"}."
    }

    /** The same on somebody's page, where they're from several books. */
    fun lockedOnPage(count: Int): String? = when {
        count <= 0 -> null
        count == 1 -> "1 more is from further on in a book you're reading."
        else -> "$count more are from further on in books you're reading."
    }

    /** For a message, with who wrote it and where it's from, and a [link] on a line of its own. */
    fun shareText(body: String, title: String, authors: List<String>, link: String? = null): String {
        val source = listOfNotNull(authors.firstOrNull(), title).map { it.trim() }.filter { it.isNotEmpty() }.joinToString(", ")
        return listOfNotNull("“$body”" + if (source.isEmpty()) "" else "\n$source", link).joinToString("\n\n")
    }

    /** For a club's discussion, with your note under it. */
    fun comment(body: String, note: String?): String = listOfNotNull("“${body.trim()}”", note?.trim()?.ifEmpty { null }).joinToString("\n\n")

    /** Why it can't be saved as it stands. */
    fun problem(body: String, percent: Double?, onlyMe: Boolean): String? = when {
        body.isEmpty() -> "Type or paste the passage first."
        length(body) > MAX -> "Quotes can be ${Words.formatCount(MAX)} characters at most. This one is ${Words.formatCount(length(body))}."
        !onlyMe && percent == null -> "Say where in the book it is, so it stays hidden from friends who haven't got there. Or keep it to Only me."
        else -> null
    }

    /** The page a place falls on in a copy of [totalPages]. */
    fun pageAt(percent: Double, totalPages: Int): Int = maxOf(1, Math.round(percent / 100 * totalPages).toInt())

    /** The page a label like "p. 214" names. */
    fun pageIn(label: String?): Int? = label?.takeIf { it.startsWith("p. ") }?.drop(3)?.takeIf { number -> number.all(Char::isDigit) }?.toIntOrNull()
}

/** What a picture of a quote can hold (src/domain/quote-card.ts). The website draws it. */
object QuoteCards {
    private class Room(val width: Int, val height: Int)

    private val SIZES = listOf(76, 66, 58, 50, 44, 38, 34, 30)
    private const val LINE = 1.3
    private const val CHARACTER = 0.5

    /** What's left for the passage beside the margins, the mark above it and the book's line below. */
    private val PictureShape.room get() = when (this) {
        PictureShape.Square -> Room(1080 - 2 * 96, 1080 - 2 * 96 - 330)
        PictureShape.Tall -> Room(1080 - 2 * 96, 1920 - 2 * 96 - 620)
    }

    private fun fits(body: String, shape: PictureShape): Boolean = SIZES.any { size ->
        val across = maxOf(8, (shape.room.width / (size * CHARACTER)).toInt())
        body.split('\n').sumOf { maxOf(1, ceil(it.length.toDouble() / across).toInt()) } * size * LINE <= shape.room.height
    }

    /** About how many characters of plain prose there's room for. */
    private fun holds(shape: PictureShape): Int {
        val across = (shape.room.width / (SIZES.last() * CHARACTER)).toInt()
        val lines = (shape.room.height / (SIZES.last() * LINE)).toInt()
        return (across * lines * 0.9 / 10).toInt() * 10
    }

    /** Why a passage can't be drawn in a shape. */
    fun problem(body: String, shape: PictureShape): String? {
        if (body.isBlank()) return "There's no passage to put on a card."
        if (fits(body, shape)) return null
        val most = Words.formatCount(holds(shape))
        return if (shape == PictureShape.Square && fits(body, PictureShape.Tall)) "That's too long for a square card (about $most characters fit). Try the tall one, or trim the passage."
        else "That's too long for a card (about $most characters fit). Trim the passage to share it as a picture."
    }
}
