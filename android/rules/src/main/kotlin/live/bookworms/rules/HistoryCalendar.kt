package live.bookworms.rules

import java.time.YearMonth

/** The calendar your reading history lies on, Monday first (src/domain/history.ts). A month is written YYYY-MM. */
object HistoryCalendar {
    private val DAY = Regex("""\d{4}-\d{2}-\d{2}""")

    fun month(day: String): String = day.take(7)

    fun add(month: String, months: Int): String = YearMonth.parse(month).plusMonths(months.toLong()).toString()

    fun lastDay(month: String): String = YearMonth.parse(month).atEndOfMonth().toString()

    /** Its weeks, seven days each, with nothing before the 1st and after the last day. */
    fun weeks(month: String): List<List<String?>> {
        val days = YearMonth.parse(month).let { all -> (1..all.lengthOfMonth()).map { all.atDay(it).toString() } }
        val before = Days.weekday(days.first())
        return (List(before) { null } + days).chunked(7) { week -> List(7) { week.getOrNull(it) } }
    }

    /** The day a month opens on: the one [asked] for if it's in it and not to come, today in this month, else the [last] day with reading, else its 1st. */
    fun dayToShow(month: String, today: String, last: String?, asked: String? = null): String = when {
        asked != null && DAY.matches(asked) && asked in "$month-01"..lastDay(month) && asked <= today -> asked
        month(today) == month -> today
        else -> last ?: "$month-01"
    }

    /** "December 2026" */
    fun monthTitle(month: String): String = Days.text("$month-01", "MMMM yyyy")

    /** "Thursday, December 3", with the year if it isn't [today]'s. */
    fun dayTitle(day: String, today: String): String = Days.text(day, if (day.take(4) == today.take(4)) "EEEE, MMMM d" else "EEEE, MMMM d, yyyy")
}
