package live.bookworms.rules

import java.text.NumberFormat
import java.time.Instant
import java.time.LocalDate
import java.time.Month
import java.time.ZoneOffset
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.serialization.Serializable

/** What a club wants to read together in a year (src/domain/club-goals.ts). The database counts it. */
object ClubGoal {
    /** What is counted, how many a goal can be, and what one press of a button adds. */
    enum class Kind(val key: String, val range: IntRange, val step: Int) {
        Books("books", 1..5_000, 1), Pages("pages", 100..5_000_000, 500);

        /** "book" or "books". */
        internal fun of(count: Int) = if (count == 1) key.removeSuffix("s") else key

        companion object {
            /** Null for one this version of the app doesn't know. */
            fun of(key: String?): Kind? = entries.find { it.key == key }
        }
    }

    enum class Status(val key: String) { Upcoming("upcoming"), Done("done"), Ahead("ahead"), OnTrack("on_track"), Behind("behind"), Over("over") }

    /** How it's going, and what to say of that. */
    data class Pace(val status: Status, val line: String)

    @Serializable
    data class Goal(val kind: Kind, val target: Int, val progress: Int, val year: Int) {
        /** "60 books together in 2027" */
        val title: String get() = "${amount(kind, target)} together in $year"

        /** "18 of 60 books" */
        val progressText: String get() = "${Words.formatCount(progress)} of ${amount(kind, target)}"

        /** From 0 to 1. */
        val share: Double get() = if (target > 0) (progress.toDouble() / target).coerceIn(0.0, 1.0) else 0.0

        /** Against an even pace through the year, on [today] ("2027-07-01") where you are. */
        fun pace(today: String): Pace {
            val day = LocalDate.parse(today)
            if (progress >= target) return Pace(Status.Done, if (progress > target) "Goal reached, ${amount(kind, progress - target)} over." else "Goal reached!")
            if (day.year < year) return Pace(Status.Upcoming, "Starts January 1. Everything members read in $year counts.")
            val left = target - progress
            if (day.year > year) return Pace(Status.Over, "The year ended ${amount(kind, left)} short.")
            val days = day.lengthOfYear()
            val pages = kind == Kind.Pages
            val ahead = progress - target.toDouble() * day.dayOfYear / days
            // Pages swing by hundreds in a day.
            val margin = if (pages) max(50.0, target / 100.0) else 1.0
            val perMonth = left / max(0.25, (days - day.dayOfYear + 1).toDouble() / days * 12)
            val each = if (pages) Words.formatCount(ceil(perMonth / 10).toInt() * 10) else NumberFormat.getNumberInstance(Locale.US).format((perMonth * 10).roundToInt() / 10.0)
            return when {
                ahead >= margin -> Pace(Status.Ahead, "${amount(kind, if (pages) ahead.roundToInt() else floor(ahead).toInt())} ahead of pace")
                ahead > -margin -> Pace(Status.OnTrack, "Right on track. About $each ${kind.of(2)} a month keeps it there.")
                perMonth >= left -> Pace(Status.Behind, "${Words.formatCount(left)} to go, ${if (day.dayOfYear == days) "last day of the year" else "${Words.counted(days - day.dayOfYear, "day")} left"}.")
                else -> Pace(Status.Behind, "${amount(kind, if (pages) (-ahead).roundToInt() else ceil(-ahead).toInt())} behind pace. About $each a month gets you there.")
            }
        }
    }

    const val RULES = "Every member's reading counts, in any format: books finished that year, or pages read (up to 400 from one book a day, imported history left out). Members who keep their reading to friends or to themselves aren't counted."

    /** "1,200 pages" */
    fun amount(kind: Kind, count: Int): String = "${Words.formatCount(count)} ${kind.of(count)}"

    fun mine(kind: Kind, count: Int): String = "${amount(kind, count)} from you"

    /** What a new one starts from: a book, or 300 pages, a month for everyone. */
    fun suggested(kind: Kind, members: Int): Int = max(1, members).let { people ->
        if (kind == Kind.Books) max(12, people * 12) else max(1_000, (people * 3_600 / 500.0).roundToInt() * 500)
    }

    fun hint(kind: Kind, members: Int): String =
        "About ${if (kind == Kind.Books) "a book" else "300 pages"} a month each is ${Words.formatCount(suggested(kind, members))} for ${Words.counted(members, "member")}."

    /** Next year's in a line: "2027 goal: 60 books", or when it starts. */
    fun ahead(year: Int, goal: Goal?): String = if (goal == null) "$year starts January 1" else "$year goal: ${amount(goal.kind, goal.target)}"

    /** Before there is one. */
    fun prompt(year: Int, canEdit: Boolean): String =
        if (canEdit) "Pick a number of books or pages for $year and everyone's reading adds to it." else "Your club hasn't set a $year goal yet. The owner or an admin can set one."

    /** The year it is for the database. */
    fun year(now: Instant): Int = now.atZone(ZoneOffset.UTC).year

    /** In December, the year to plan ahead for. */
    fun nextYear(now: Instant): Int? = now.atZone(ZoneOffset.UTC).let { if (it.month == Month.DECEMBER) it.year + 1 else null }

    private val YEAR = Regex("[0-9]{4}")

    /** The year in a link, or null when a goal can't have that one. */
    fun yearOf(text: String?): Int? = text?.takeIf(YEAR::matches)?.toInt()?.takeIf { it in 2000..2100 }
}
