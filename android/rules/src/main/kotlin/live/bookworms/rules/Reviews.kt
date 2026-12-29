package live.bookworms.rules

/** What a review can say besides its words (src/domain/reviews.ts; the database checks the same). */
object Reviews {
    val MOODS = listOf(
        "adventurous", "challenging", "dark", "emotional", "funny", "hopeful", "informative",
        "inspiring", "lighthearted", "mysterious", "reflective", "relaxing", "sad", "tense",
    )
    val PACES = listOf("slow", "medium", "fast")
    const val MOST_MOODS = 5

    /** Said once that many are picked, so a tap on another isn't left unanswered. */
    const val MOODS_FULL = "That's $MOST_MOODS. Take one off to pick another."
    const val MAX_LENGTH = 5000

    /** [moods] with [mood] added or taken off, in the list's order. A sixth isn't added. */
    fun toggle(moods: List<String>, mood: String): List<String> = when {
        mood in moods -> moods - mood
        moods.size >= MOST_MOODS -> moods
        else -> MOODS.filter { it in moods || it == mood }
    }

    /** "Dark · hopeful · fast pace", or null with neither. */
    fun tags(moods: List<String>, pace: String?): String? =
        (moods + listOfNotNull(pace?.let { "$it pace" })).joinToString(" · ").replaceFirstChar { it.uppercaseChar() }.ifEmpty { null }

    /** After the name of somebody who left stars or [words]: what they did with the book. */
    fun line(status: String, words: Boolean): String = when (status) {
        "finished" -> "finished it"
        "did_not_finish" -> "didn't finish it"
        else -> if (words) "reviewed it" else "rated it"
    }

    /** Over a review while you're partway through the book yourself, with your spoiler shield on. */
    fun shield(percent: String, firstName: String, words: Boolean): String =
        if (words) "You're $percent through this one. $firstName's review and its replies wait until you finish."
        else "You're $percent through this one. The replies wait until you finish."

    /** For somebody you're reading the book together with. What they gave it comes when you finish. */
    fun waits(firstName: String): String = "You're reading this together. What $firstName thought opens when you finish too."
}
