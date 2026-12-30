package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** What a day's reading is counted in, and the most a goal can ask of a day. */
@Serializable
enum class PaceUnit(val key: String, val most: Int) {
    @SerialName("pages") Pages("pages", 500),
    @SerialName("minutes") Minutes("minutes", 1_440),
}

/** Reading a little more than you do: [from] what an average day was when you set it to [target], by [endsOn] (YYYY-MM-DD). */
@Serializable
data class PaceGoal(val unit: PaceUnit, val from: Int, val target: Int, val endsOn: String)

/** An average day of the week that ends on [endsOn]. */
@Serializable
data class WeekAverage(val endsOn: String, val pages: Int = 0, val minutes: Int = 0) {
    fun of(unit: PaceUnit): Int = if (unit == PaceUnit.Pages) pages else minutes
}

/** How it's going. [over]: the day has passed, and it's time for a new one. */
@Serializable
data class PaceProgress(val headline: String, val detail: String, val reached: Boolean, val over: Boolean)

/** Reading a little more (src/domain/pace-goal.ts). */
object PaceGoals {
    /** [now] is an average day of the last seven. */
    fun progress(goal: PaceGoal, now: Int, today: String): PaceProgress {
        val amount = "${FinishPlans.amount(now, goal.unit)} a day"
        val from = Words.formatCount(goal.from)
        val target = Words.formatCount(goal.target)
        val by = FinishPlans.date(goal.endsOn, today)
        val reached = now >= goal.target
        val over = goal.endsOn < today
        return PaceProgress(
            headline = when {
                now > goal.from -> "$amount, up from $from"
                now == goal.from -> "$amount, right where you started"
                else -> "$amount this past week. You started at $from."
            },
            detail = if (reached) "You reached your goal of $target." else if (over) "Your goal was $target by $by. Ready for a new one?" else "Your goal is $target by $by.",
            reached = reached, over = over,
        )
    }

    /** What a new one counts: what your day's goal does, unless only the other has been logged lately. */
    fun startingUnit(usual: PaceUnit, average: DailyAverage): PaceUnit {
        val other = PaceUnit.entries.first { it != usual }
        return if (average.of(usual) == 0 && average.of(other) > 0) other else usual
    }

    /** A fifth above what you read now, one more at least. */
    fun suggestTarget(average: Int, unit: PaceUnit): Int = maxOf(average + 1, Math.round(average * 1.2).toInt()).coerceAtMost(unit.most)

    /** The end of this month, or of the next when that's less than three weeks away. */
    fun suggestEnd(today: String): String {
        val end = Days.monthEnd(today)
        return if (Days.daysBetween(today, end) >= 21) end else Days.monthEnd(Days.addDays(end, 1))
    }

    /** "Dec 10", or "Now" for the week up to today. */
    fun weekLabel(endsOn: String, today: String): String = if (endsOn >= today) "Now" else Days.shortDay(endsOn)
}
