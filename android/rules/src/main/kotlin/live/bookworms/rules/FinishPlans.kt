package live.bookworms.rules

import kotlin.math.abs
import kotlin.math.ceil
import kotlinx.serialization.Serializable

/** What you get through on an average day lately. */
@Serializable
data class DailyAverage(val pages: Int = 0, val minutes: Int = 0) {
    fun of(unit: PaceUnit): Int = if (unit == PaceUnit.Pages) pages else minutes
}

/** One of your books with a day to finish it by: yours, or its [club]'s. */
@Serializable
data class FinishGoal(val userBookId: String, val bookId: String, /** YYYY-MM-DD */ val finishBy: String, val remind: Boolean = false, val club: Club? = null) {
    @Serializable
    data class Club(val id: String, val name: String)
}

/** As much of a copy as a plan needs. */
@Serializable
data class PlanCopy(val percent: Double, val format: String? = null, val pages: Int? = null, val seconds: Int? = null)

/** What finishing by a day takes: "14 pages a day", whether that [fits] how much you read now, and why. */
data class FinishPlan(val perDay: String, val fits: Boolean?, val note: String?)

/** Finishing a book by a day (src/domain/finish-by.ts). */
object FinishPlans {
    /** Null once the day has passed or the book is done. */
    fun of(copy: PlanCopy, finishBy: String, today: String, average: DailyAverage?): FinishPlan? {
        val share = (100 - copy.percent) / 100
        val pages = copy.pages?.takeIf { it > 0 }
        val seconds = copy.seconds?.takeIf { it > 0 }
        if (share <= 0 || finishBy < today) return null
        val unit = if (copy.format == "audiobook") PaceUnit.Minutes.takeIf { seconds != null } else PaceUnit.Pages.takeIf { pages != null }
        val left = when (unit) {
            PaceUnit.Pages -> Math.round(share * pages!!).coerceAtLeast(1).toDouble()
            PaceUnit.Minutes -> share * seconds!! / 60
            null -> share * 100
        }
        val days = Days.daysBetween(today, finishBy) + 1
        // Less a hair, so 28 pages over 2 days that come out as 14.000000001 stay 14.
        val perDay = ceil(left / days - 1e-9).toInt().coerceAtLeast(1)
        val now = unit?.let { average?.of(it) } ?: 0
        val fits = if (now > 0) now >= perDay else null
        val note = fits?.let {
            "You read about ${amount(now, unit)} a day now" +
                if (it) ", so this fits." else ". At that pace you'd finish by ${date(Days.addDays(today, ceil(left / now).toInt() - 1), today)}."
        }
        return FinishPlan("${amount(perDay, unit)} ${if (days == 1) "today" else "a day"}", fits, note)
    }

    /** "14 pages a day gets you there" */
    fun line(plan: FinishPlan?, finishBy: String, today: String): String = when {
        plan != null -> "${plan.perDay} gets you there"
        finishBy < today -> "That day has passed. Pick a new one."
        else -> "Finished"
    }

    /** "By January 10", or "For Early Birds, January 14" when the day is a club's. */
    fun label(finishBy: String, club: FinishGoal.Club?, today: String): String = date(finishBy, today).let { if (club == null) "By $it" else "For ${club.name}, $it" }

    /** "January 10", with the year only when it's far enough off to wonder which one. */
    fun date(day: String, today: String): String = Days.text(day, if (abs(Days.daysBetween(today, day)) < 300) "MMMM d" else "MMMM d, yyyy")

    /** The last day a book can be finished by: a year out is plenty. */
    fun latest(today: String): String = Days.addDays(today, 366)

    /** "14 pages", "1 minute", "3%". */
    fun amount(count: Int, unit: PaceUnit?): String = if (unit == null) "$count%" else Words.counted(count, unit.key.removeSuffix("s"))
}
