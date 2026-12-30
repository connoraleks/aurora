package live.bookworms.rules

import java.text.NumberFormat
import java.util.Locale
import kotlinx.serialization.Serializable

/** The year's goal and how it's going, as the website works it out (src/domain/stats.ts). */
@Serializable
data class GoalPace(
    val target: Int,
    val finished: Int,
    val percent: Int,
    /** How many ahead of an even pace, or behind it when it's below 0. */
    val delta: Int,
    val status: String,
    val perMonthNeeded: Double,
    /** Days left in the year after today. */
    val daysLeft: Int = 0,
    /** "books", "pages" or "hours" */
    val unit: String = "books",
) {
    private fun name(count: Int) = if (count == 1) unit.removeSuffix("s") else unit

    /** "3 of 24 books" */
    val count: String get() = "${Words.formatCount(finished)} of ${Words.formatCount(target)} ${name(target)}"

    val words: String
        get() = when (status) {
            "done" -> if (finished > target) "Goal smashed, ${Words.formatCount(finished - target)} over." else "Goal reached!"
            "ahead" -> "${Words.formatCount(delta)} ${name(delta)} ahead of schedule"
            "behind" -> {
                val left = target - finished
                if (perMonthNeeded >= left) {
                    "${Words.formatCount(left)} to go, ${if (daysLeft == 0) "last day of the year" else "${Words.counted(daysLeft, "day")} left"}."
                } else {
                    "${Words.formatCount(-delta)} ${name(-delta)} behind pace. About ${NumberFormat.getInstance(Locale.US).format(perMonthNeeded)} a month gets you there."
                }
            }
            else -> "Right on track"
        }
}
