package live.bookworms.rules

import java.time.Duration
import java.time.Instant

/** Whether somebody comes to a meeting. */
enum class Coming(val key: String, val label: String) {
    Going("going", "Going"), Maybe("maybe", "Maybe"), No("not_going", "Can't make it");

    companion object {
        /** Null for an answer this version doesn't know. */
        fun of(key: String): Coming? = entries.find { it.key == key }
    }
}

/** What's said about a club's meeting, apart from when it is (MeetingTimes). */
object Meetings {
    /** How long one can take, in minutes, and how long it does unless somebody says. */
    val LENGTHS = listOf(30, 60, 90, 120, 180)
    const val USUAL = 90

    /** "3 going · 1 maybe". Who can't come isn't counted. */
    fun summary(answers: List<Coming>): String =
        listOf(Coming.Going, Coming.Maybe).mapNotNull { coming -> answers.count { it == coming }.takeIf { it > 0 }?.let { "$it ${coming.key}" } }.joinToString(" · ").ifEmpty { "No RSVPs yet" }

    /** "45 min", "1½ hours", "1 h 45 min" */
    fun length(minutes: Int): String {
        val hours = minutes / 60
        return when {
            hours == 0 -> "$minutes min"
            minutes == 60 -> "1 hour"
            minutes % 60 == 0 -> "$hours hours"
            minutes % 60 == 30 -> "$hours½ hours"
            else -> "$hours h ${minutes % 60} min"
        }
    }

    /** The most characters each part of it can have. */
    const val LONGEST_TITLE = 120
    const val LONGEST_PLACE = 300
    const val LONGEST_LINK = 500
    const val LONGEST_NOTES = 4_000

    fun tooLong(text: String, most: Int): String? = Words.length(text).takeIf { it > most }?.let { "That's ${Words.counted(it, "character")}. This can have ${Words.formatCount(most)}." }

    private val link = Regex("""https://\S+""")

    /** What's wrong with a [link] to a video call. None is fine. */
    fun videoProblem(link: String): String? = if (link.isEmpty() || this.link.matches(link)) null else "Video links must start with https://"

    /** Both [at] and [ends] as the database writes them. Null when nobody can say. */
    fun end(at: String, ends: String?): Instant? {
        val start = MeetingTimes.moment(at) ?: return null
        return ends?.let(MeetingTimes::moment) ?: start.plus(Duration.ofMinutes(USUAL.toLong()))
    }

    fun minutes(at: String, ends: String?): Int = end(at, ends)?.let { Duration.between(MeetingTimes.moment(at), it).toMinutes().toInt() } ?: USUAL
}
