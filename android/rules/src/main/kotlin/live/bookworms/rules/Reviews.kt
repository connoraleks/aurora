package live.bookworms.rules

import java.time.Duration
import java.time.LocalDate
import java.time.ZoneOffset
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** What a cheer or an answer is about: their words, their stars, or only that they finished. */
@Serializable
enum class ReviewPart(val key: String) {
    @SerialName("review") Review("review"),
    @SerialName("rating") Rating("rating"),
    @SerialName("finish") Finish("finish");

    companion object {
        fun of(review: String?, rating: Int?): ReviewPart = if (!review.isNullOrEmpty()) Review else if (rating != null) Rating else Finish
    }
}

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

    /** Of an answer under one. */
    const val MOST_IN_REPLY = 1000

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

    /**
     * Between their name and the book's title in the feed: "finished" for one they finished within
     * about a week of that, and what they did with it for one they came back to.
     */
    fun verb(status: String, rating: Int?, review: String?, finishedOn: String?, at: String): String {
        if (status == "did_not_finish") return "didn't finish"
        val finished = finishedOn?.let { LocalDate.parse(it.take(10)).atStartOfDay(ZoneOffset.UTC).toInstant() }
        val fresh = finished != null && Duration.between(finished, Days.instant(at)).abs() <= FRESH
        return if (status == "finished" && fresh) "finished" else when (ReviewPart.of(review, rating)) {
            ReviewPart.Review -> "reviewed"
            ReviewPart.Rating -> "rated"
            ReviewPart.Finish -> "finished"
        }
    }

    private val FRESH: Duration = Duration.ofDays(8)

    /** The way to the replies under a review: how many there are. */
    fun replyLabel(count: Int): String = if (count <= 0) "Reply" else if (count == 1) "1 reply" else "$count replies"

    /** Why a reply didn't go up, by what the database said. */
    fun replyError(said: String): String = when {
        "review_reply_rate_limit" in said -> "You've written a lot of replies today. Try again tomorrow."
        "review not found" in said -> "That review isn't there anymore."
        "review_replies_body_length" in said -> "Replies can be $MOST_IN_REPLY characters at most."
        else -> "Couldn't post your reply. Try again."
    }

    /** For somebody you're reading the book together with. What they gave it comes when you finish. */
    fun waits(firstName: String): String = "You're reading this together. What $firstName thought opens when you finish too."
}
