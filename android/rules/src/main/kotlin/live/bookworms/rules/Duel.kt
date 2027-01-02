package live.bookworms.rules

import java.time.Duration
import java.time.Instant

/** What decides a duel. */
enum class DuelMetric(val key: String, val label: String, val hint: String) {
    Pages("pages", "Most pages", "Whoever reads the most pages, in any format."),
    Days("days", "Most days read", "Whoever reads on the most days. Good for steady readers."),
    Finish("finish", "First to finish a book", "Pick a book you both want to read. First to finish it wins.");

    /** "Most pages in a week", "First to finish Dune" */
    fun title(days: Int?, book: String?): String = if (this == Finish) "First to finish ${book ?: "the book"}" else "$label in ${if (days == 14) "two weeks" else "a week"}"

    /** "120 pages", "4 days", "62%". Null is one that somebody keeps to themselves. */
    fun says(score: Double?): String = when {
        score == null -> "Private"
        this == Finish -> if (score >= 100) "Finished" else Percent.text(score)
        else -> Words.counted(score.toInt(), if (this == Pages) "page" else "day")
    }

    /** How much of a bar a [score] of [side] is: a race goes to the end of the book, and otherwise who's ahead has all of it. */
    fun share(score: Double, side: DuelSide): Float = (score / if (this == Finish) 100.0 else maxOf(side.mine, side.theirs ?: 0.0, 1.0)).coerceIn(0.0, 1.0).toFloat()

    companion object {
        fun of(key: String): DuelMetric? = entries.find { it.key == key }
    }
}

enum class DuelStatus(val key: String) {
    Pending("pending"), Active("active"), Finished("finished");

    companion object {
        fun of(key: String): DuelStatus? = entries.find { it.key == key }
    }
}

/**
 * Two friends against each other (src/domain/competition.ts), for so many [days] or through the book [bookId].
 * A score is null before it starts, and for the other side of a race on a book they keep private.
 */
data class Duel(
    val id: String, val challengerId: String, val opponentId: String, val metric: DuelMetric, val bookId: String?, val days: Int?, val status: DuelStatus, val endsAt: String?,
    val challengerScore: Double?, val opponentScore: Double?, val winnerId: String?,
) {
    /** "Most pages in a week", "First to finish Dune" */
    fun title(book: String?): String = metric.title(days, book)

    fun otherId(viewer: String): String = if (challengerId == viewer) opponentId else challengerId

    /** As the [viewer] sees it, against somebody whose first name is [other]. */
    fun side(viewer: String, other: String, now: Instant): DuelSide {
        val iChallenged = challengerId == viewer
        val mine = (if (iChallenged) challengerScore else opponentScore) ?: 0.0
        val theirs = (if (iChallenged) opponentScore else challengerScore) ?: if (metric == DuelMetric.Finish && status != DuelStatus.Pending) null else 0.0
        val ended = when {
            status != DuelStatus.Finished -> null
            winnerId == null -> DuelSide.Ended.Draw
            else -> if (winnerId == viewer) DuelSide.Ended.Won else DuelSide.Ended.Lost
        }
        val line = when {
            status == DuelStatus.Pending -> if (iChallenged) "Waiting for $other to answer" else "$other challenged you"
            ended == DuelSide.Ended.Draw -> "A draw"
            ended == DuelSide.Ended.Won -> "You won"
            ended == DuelSide.Ended.Lost -> "$other won"
            theirs == null -> "$other keeps this book private"
            else -> listOfNotNull(
                if (mine == theirs) "Level" else if (mine > theirs) "You're ahead" else "$other is ahead",
                endsAt?.takeIf { metric != DuelMetric.Finish }?.let { Duels.timeLeft(Days.instant(it), now) },
            ).joinToString(" · ")
        }
        return DuelSide(iChallenged, mine, theirs, line, ended)
    }
}

/** A duel from one side. The [line] says where it stands, or how it [ended]. */
data class DuelSide(val iChallenged: Boolean, val mine: Double, val theirs: Double?, val line: String, val ended: Ended?) {
    enum class Ended { Won, Lost, Draw }
}

object Duels {
    /** In days. */
    val LENGTHS = listOf(7, 14)
    private const val LONGEST = 120

    /** "3 days left", "5 hours left", "Ends soon" */
    fun timeLeft(ends: Instant, now: Instant): String {
        val left = Duration.between(now, ends)
        return when {
            left <= Duration.ofHours(1) -> "Ends soon"
            left < Duration.ofDays(1) -> "${Words.counted(left.toHours().toInt(), "hour")} left"
            else -> "${Words.counted(left.toDays().toInt(), "day")} left"
        }
    }

    /** What the database says to a duel that can't be, as a sentence. It says it in plain words, and anything longer isn't for a reader. */
    fun says(error: String): String? = if (error.isEmpty() || error.length > LONGEST) null else "${error.replaceFirstChar(Char::uppercase)}."
}
