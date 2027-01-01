package live.bookworms.rules

import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

/**
 * Calendar days, written YYYY-MM-DD as the database keeps them (src/domain/days.ts). A day has
 * no time zone, so only [dayKey] takes one.
 */
object Days {
    private val short = DateTimeFormatter.ofPattern("MMM d", Locale.US)
    private val dayTime = DateTimeFormatter.ofPattern("MMM d 'at' h:mm a", Locale.US)

    /** A day, also when a time follows it. */
    private fun day(text: String): LocalDate = LocalDate.parse(text.take(10))

    /** A moment as the database writes it ("2026-12-24T03:30:00.5+00:00"). */
    fun instant(text: String): Instant = OffsetDateTime.parse(text).toInstant()

    /** "Just now", "12 min ago", "3 h ago", and from a day on the date, with its year when it isn't this one. */
    fun noteTime(at: Instant, now: Instant, zone: ZoneId): String {
        val minutes = Duration.between(at, now).toMinutes()
        val day = at.atZone(zone).toLocalDate()
        return when {
            minutes < 1 -> "Just now"
            minutes < 60 -> "$minutes min ago"
            minutes < 24 * 60 -> "${minutes / 60} h ago"
            else -> text("$day", if (day.year == now.atZone(zone).year) "MMM d" else "MMM d, yyyy")
        }
    }

    /** "Dec 25 at 9:31 PM" */
    fun dayTime(at: Instant, zone: ZoneId): String = dayTime.format(at.atZone(zone))

    /** The calendar day of an instant ("2026-12-24T03:30:00Z") in a time zone. */
    fun dayKey(instant: String, zone: String): String =
        OffsetDateTime.parse(instant).atZoneSameInstant(ZoneId.of(zone)).toLocalDate().toString()

    fun addDays(day: String, days: Int): String = day(day).plusDays(days.toLong()).toString()

    /** Whole days from [a] to [b]. */
    fun daysBetween(a: String, b: String): Int = ChronoUnit.DAYS.between(day(a), day(b)).toInt()

    /** 0 = Monday … 6 = Sunday. */
    fun weekday(day: String): Int = day(day).dayOfWeek.value - 1

    /** The last day of a day's month. */
    fun monthEnd(day: String): String = YearMonth.from(day(day)).atEndOfMonth().toString()

    /** A day in US English by a pattern: "EEEE" is "Friday". */
    fun text(day: String, pattern: String): String = DateTimeFormatter.ofPattern(pattern, Locale.US).format(day(day))

    /** "Dec 24" */
    fun shortDay(day: String): String = short.format(day(day))
}
