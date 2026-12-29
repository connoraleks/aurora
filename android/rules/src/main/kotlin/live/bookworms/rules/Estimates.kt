package live.bookworms.rules

/** When a book will be finished at the reader's pace, as the website works it out (GET /api/v1/stats). */
data class FinishEstimate(
    /** "223 pages left" */
    val remaining: String,
    val percentPerDay: Double?,
    val daysLeft: Int?,
    val finishDate: String?,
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
}
