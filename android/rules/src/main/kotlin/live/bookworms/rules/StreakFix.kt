package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
enum class FixState {
    @SerialName("read") Read,
    @SerialName("fixed") Fixed,
    @SerialName("missed") Missed,
}

@Serializable
data class FixDay(val date: String, val state: FixState)

/** The week up to yesterday, oldest first, and how many fixes are left. */
@Serializable
data class FixWeek(val days: List<FixDay>, val left: Int)

/**
 * A day you read and forgot to log, marked afterwards (src/domain/streak-fix.ts). It keeps a streak
 * going and counts for nothing else. The database keeps the limits.
 */
object StreakFix {
    /** How many days any 30 may have fixed. */
    private const val MOST = 4

    /** Whether there's a day to fix or to take back, for somebody who has read before. */
    fun shows(week: FixWeek, hasActivity: Boolean): Boolean = hasActivity && week.days.any { it.state != FixState.Read }

    fun note(left: Int): String {
        val fixes = if (left == 0) "No fixes left for now" else "${Words.counted(left, "fix", "fixes")} left"
        return "Read but forgot to log? Mark the day and your streak keeps going. It adds no pages. $fixes (up to $MOST in any 30 days)."
    }

    /** What the database's no means. */
    fun error(message: String): String = when {
        "no_fixes_left" in message -> "You can fix up to $MOST days in any 30."
        "too_old" in message -> "You can fix a day from the past week."
        "not_past" in message -> "Pick a day before today."
        else -> "Couldn't fix that day. Try again."
    }

    /** "Mon 14" */
    fun short(date: String): String = Days.text(date, "EEE d")

    /** "Monday, December 14" */
    fun long(date: String): String = Days.text(date, "EEEE, MMMM d")

    /** The day aloud, with what a tap does. */
    fun says(day: FixDay): String = long(day.date) + when (day.state) {
        FixState.Read -> ": read"
        FixState.Fixed -> ": fixed. Undo"
        FixState.Missed -> ": missed. Mark as read"
    }
}
