package live.bookworms.rules

import java.text.NumberFormat
import java.util.Locale

/** The small wording that turns up all over the app (src/domain/words.ts, ios/Shared/Words.swift). */
object Words {
    /** In whole characters, as the database counts them: an emoji is one. */
    fun length(text: String): Int = text.codePointCount(0, text.length)

    /** "1,234". The app is in US English, whatever the phone is set to. */
    fun formatCount(n: Int): String = NumberFormat.getIntegerInstance(Locale.US).format(n)

    /** What was typed, without the spaces around it and with one between its words. */
    fun oneLine(text: String): String = text.map { if (it.isWhitespace()) ' ' else it }.joinToString("").split(' ').filter { it.isNotEmpty() }.joinToString(" ")

    /** "1 book", "1,234 books", "2 finishes". */
    fun counted(n: Int, one: String, many: String = one + "s"): String = "${formatCount(n)} ${if (n == 1) one else many}"

    /** "3 new". Past 99 nobody counts. */
    fun fresh(n: Int): String = "${upTo99(n)} new"

    fun upTo99(n: Int): String = if (n > 99) "99+" else "$n"

    /** "3.5 stars" for a rating of 7: ratings are kept in halves, 1 to 10. */
    fun formatStars(rating: Int): String = "${rating / 2}${if (rating % 2 == 1) ".5" else ""} ${if (rating == 2) "star" else "stars"}"

    /** "Ana" for "Ana de la Cruz". */
    fun firstName(name: String): String = name.trim().split(Regex("\\s+")).first().ifEmpty { name }

    /** "Ana's", and "The Night Owls'" for a name that ends in s. */
    fun possessive(name: String): String = name + if (name.endsWith("s")) "'" else "'s"

    /** "Piranesi", "Piranesi and Circe", "Piranesi, Circe and Emma": all of them. */
    fun listed(items: List<String>, word: String = "and"): String =
        if (items.size < 2) items.firstOrNull().orEmpty() else "${items.dropLast(1).joinToString(", ")} $word ${items.last()}"

    /** "1st", "12th" */
    fun ordinal(n: Int): String = "$n" + if (n % 100 in 11..13) "th" else when (n % 10) {
        1 -> "st"
        2 -> "nd"
        3 -> "rd"
        else -> "th"
    }

    /** "Ana, Leo and 3 more": up to three are all named, a longer list only by its first two. */
    fun listedShort(items: List<String>, rest: String = "more"): String {
        if (items.size <= 3) return listed(items)
        val left = items.size - 2
        return "${items[0]}, ${items[1]} and $left ${if (rest == "others" && left == 1) "other" else rest}"
    }
}
