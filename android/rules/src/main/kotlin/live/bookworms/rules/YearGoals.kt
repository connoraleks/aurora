package live.bookworms.rules

import java.time.LocalDate
import java.time.Month
import java.util.Locale
import kotlin.math.roundToInt
import kotlinx.serialization.Serializable

/**
 * What a year's goal counts: books finished, pages read (listening counts as the pages heard) or
 * hours (GOAL_LIMITS in src/domain/stats.ts). [most] is as far as a goal can go, [suggest] what a
 * new one starts from and [step] what one press adds.
 */
enum class GoalUnit(val key: String, val most: Int, val suggest: Int, val step: Int, val hint: String) {
    Books("books", 1_000, 12, 1, "Counts books marked finished this year."),
    Pages("pages", 500_000, 5_000, 250, "Counts pages you read, plus listening counted as the pages you heard."),
    Hours("hours", 5_000, 100, 5, "Counts hours you read with the timer or listen to audiobooks.");

    val label: String get() = name

    /** "book" or "books". */
    fun of(count: Int): String = if (count == 1) key.removeSuffix("s") else key
}

/** A year's goal as it was set: so many of a unit. */
@Serializable
data class GoalChoice(val unit: String, val target: Int) {
    constructor(unit: GoalUnit, target: Int) : this(unit.key, target)

    /** Null for one this version of the app can't count in. */
    val known: GoalUnit? get() = GoalUnit.entries.find { it.key == unit }

    /** "24 books" */
    val text: String get() = "${Words.formatCount(target)} ${known?.of(target) ?: unit}"
}

/** Next year, whose goal can be set all through December. */
@Serializable
data class UpcomingGoal(val year: Int, val goal: GoalChoice? = null)

/** A year whose goal can be set. Nothing counts toward one that starts [later]. */
@Serializable
data class GoalYear(val year: Int, val goal: GoalChoice?, val later: Boolean = false)

/** A year's goal while it's changed. [target] is null while nothing is typed. */
@Serializable
data class GoalDraft(val unit: GoalUnit, val target: Int?, val saved: GoalChoice?, private val left: Map<GoalUnit, Int?> = emptyMap()) {
    /** The same in another unit, from the number you left there, the one it has or one that suits it. */
    fun counting(unit: GoalUnit): GoalDraft = if (unit == this.unit) this else
        copy(unit = unit, target = left[unit] ?: saved?.target?.takeIf { saved.known == unit } ?: unit.suggest, left = left + (this.unit to target))

    /** What it would be saved as, or null with a number it can't have. */
    val choice: GoalChoice? get() = target?.takeIf { it in 1..unit.most }?.let { GoalChoice(unit, it) }

    val changed: Boolean get() = of(saved).let { it.unit != unit || it.target != target }

    /** "2.5": whole pages, and the others with one decimal where they need it. */
    val perMonth: String?
        get() {
            val each = (choice ?: return null).target / 12.0
            if (unit == GoalUnit.Pages) return Words.formatCount(each.roundToInt())
            return String.format(Locale.US, "%.1f", (each * 10).roundToInt() / 10.0).removeSuffix(".0")
        }

    companion object {
        fun of(saved: GoalChoice?): GoalDraft = saved?.known.let { GoalDraft(it ?: GoalUnit.Books, if (it != null) saved?.target else GoalUnit.Books.suggest, saved) }
    }
}

object YearGoals {
    /**
     * The year Home asks for a goal for, of the one the website said to ask for (goalPromptYear in
     * src/domain/stats.ts). What the phone kept can be from before: a year that's under way, or
     * far off, isn't asked for.
     */
    fun asks(prompt: Int?, today: LocalDate): Int? = prompt?.takeIf { it == askable(today) }

    /** The year that somebody can be asked for [today]. None for most of the year. */
    fun askable(today: LocalDate): Int? = when (today.month) {
        Month.DECEMBER -> today.year + 1
        Month.JANUARY -> today.year
        else -> null
    }

    /** What the card that asks says. The year can start [later]. */
    fun promptText(later: Boolean): String = "Pick a number of books, pages or hours for the year" + if (later) ". It starts January 1." else ", and we'll tell you if you're on pace."

    /** This year, and next year when it can have one. */
    fun years(year: Int, goal: GoalChoice?, upcoming: UpcomingGoal?): List<GoalYear> = listOfNotNull(
        GoalYear(year, goal?.takeIf { it.known != null }),
        upcoming?.let { next -> GoalYear(next.year, next.goal?.takeIf { it.known != null }, later = true) },
    )

    /** The one to show first: this year's, or next year's when this one has no goal. */
    fun first(years: List<GoalYear>): GoalYear = years.firstOrNull { it.goal != null } ?: years.last()

    /** The years to save: those that changed, or else the one [shown] when it has none yet, with the number it suggests. A year you only looked at never gets one. */
    fun toSave(drafts: Map<Int, GoalDraft>, shown: Int): List<Int> =
        drafts.filterValues { it.changed }.keys.sorted().ifEmpty { listOf(shown).filter { drafts[it]?.saved == null } }
}
