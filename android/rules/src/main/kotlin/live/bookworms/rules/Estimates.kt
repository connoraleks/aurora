package live.bookworms.rules

import kotlinx.serialization.Serializable

/** When a book will be finished at the reader's pace, as the website works it out (GET /api/v1/stats). */
@Serializable
data class FinishEstimate(
    /** "223 pages left" */
    val remaining: String,
    val percentPerDay: Double? = null,
    val daysLeft: Int? = null,
    val finishDate: String? = null,
)

object Estimates {
    /** "Done by Friday at your pace", or null while there's no pace yet. [today] is the reader's own day. */
    fun finishText(estimate: FinishEstimate, today: String): String? {
        val days = estimate.daysLeft ?: return null
        val date = estimate.finishDate ?: return null
        return when {
            days <= 0 || date == today -> "Could finish today"
            days == 1 -> "Could finish tomorrow"
            days < 7 -> "Done by ${Days.text(date, "EEEE")} at your pace"
            else -> "Done by ${Days.text(date, "EEE, MMM d")} at your pace"
        }
    }

    /** "223 pages left · Done by Friday at your pace", or what it takes to know that. */
    fun line(estimate: FinishEstimate, today: String): String {
        val finish = finishText(estimate, today) ?: if (estimate.percentPerDay == null) "log a couple of times to see when you'll finish" else null
        return listOfNotNull(estimate.remaining, finish).joinToString(" · ")
    }
}
